import 'dart:async';

import 'package:get/get.dart';

import '../../../constants/app_message.dart';
import '../../../routes/app_routes.dart';
import '../../models/call_session.dart';
import '../../models/friend.dart';
import '../../models/message_receive.dart';
import '../../services/call_signaling_service.dart';
import '../../services/event_bus_service.dart';
import '../../services/livekit_call_service.dart';
import '../../services/websocket_service.dart';
import '../../ui/widgets/video/video_call_snackbar.dart';
import 'chat_base_controller.dart';

/// 聊天视频通话控制器
///
/// 通话链路分两条：
/// 1. **呼叫邀请**走 IM 主长连接的 VIDEO_MESSAGE(1002) 信封（HTTP 上行 `/api/message/media/video`），
///    body.type 是 [CallType]（700-708）——负责振铃、接听、拒绝、取消、挂断的意图传递。
/// 2. **房间与媒体**走 im-live 的 `/live` 信令（[CallSignalingService]）——加入房间后服务端下发
///    `mediaSession`（LiveKit serverUrl + 本人 token）起媒体；离开时带 reason，
///    服务端据此落通话记录（CALL_RECORD/600）。
///
/// 两条缺一不可：只发 1002 对方会振铃但双方进不了同一个媒体房间；只连信令则对方根本不知道有来电。
/// 通话状态机（参考主流 IM：振铃 → 接通中 → 已接通 → 结束）。
enum CallStatus {
  /// 空闲
  idle,

  /// 主叫呼叫中（振铃，等待对方接听）
  outgoing,

  /// 被叫来电中（振铃，等待本方接听）
  incoming,

  /// 已接受，媒体建立中
  connecting,

  /// 已接通（对端在房 + 媒体流通）
  connected,

  /// 结束中
  ending,
}

/// 聊天视频/语音通话控制器（单一通话状态机 + 超时 + 幂等收尾）。
///
/// 通话链路分两条（参考主流 IM，两条缺一不可）：
/// 1. **呼叫邀请/意图**走 IM 主长连接的 VIDEO_MESSAGE(1002)，body.type 是 [CallType]（700-708）——
///    负责振铃、接听、拒绝、取消、挂断、超时的意图传递与通话记录生成。
/// 2. **房间与媒体**走 im-live 的 `/live` 信令（[CallSignalingService]）——加入房间后服务端下发
///    `mediaSession`（LiveKit serverUrl + 本人 token）起媒体。
///
/// 「已接通」以 **im-live 房间事件为准**（对端进入房间 = 真正接通），而非仅凭一条 accept 消息，
/// 从而覆盖消息丢失/乱序；配合振铃超时（无应答自动落未接）与接通超时（媒体建不起来自动收尾），
/// 避免任一环节挂死导致的「呼叫中挂死 / 漏接来电 / 状态不同步」。
class ChatVideoController extends ChatBaseController {
  // ==================== 超时（参考主流 IM 习惯值） ====================

  /// 振铃超时：主叫无应答自动取消（落未接）、被叫未接自动收起来电
  static const Duration _ringTimeout = Duration(seconds: 35);

  /// 接通超时：接受后媒体迟迟建不起来则判失败收尾
  static const Duration _connectTimeout = Duration(seconds: 15);

  // ==================== 响应式状态 ====================

  /// 是否正在通话（idle 之外都算）
  final RxBool isInCall = false.obs;

  /// 通话状态机当前态
  final Rx<CallStatus> callStatus = CallStatus.idle.obs;

  /// 当前通话的好友信息
  final Rx<Friend?> currentCallFriend = Rx<Friend?>(null);

  /// 对方已振铃（主叫视角，由权威 RINGING 帧驱动）——通话页据此显示「对方振铃中…」
  final RxBool peerRinging = false.obs;

  /// 当前通话是否视频模式——通话中「切到语音」（对齐微信）会由权威帧降级为 false，
  /// 通话页据此切换布局/关摄像头钮。
  final RxBool isVideoCall = true.obs;

  CallSignalingService get _signaling => Get.find<CallSignalingService>();

  WebSocketService get _ws => Get.find<WebSocketService>();

  /// 通过 **WebSocket** 上行一条通话信令（VIDEO_MESSAGE(1002)）。
  ///
  /// 与消息链路一致，不再走 HTTP 的 sendVideoMessage 接口：信令封装为 IMConnectMessage
  /// 信封 `{code:1002, requestId:messageTempId, data:<callSignal>}`，服务端按 code 路由并广播给对端。
  /// 通话信令是尽力而为——可靠性由状态机的振铃/接通超时兜底，不做 ACK 等待。
  void _sendCallSignal(Map<String, dynamic> payload) {
    _ws.sendEnvelope(
      code: MessageType.videoMessage.code,
      requestId: payload['messageTempId']?.toString() ?? '',
      data: payload,
    );
  }

  // ==================== 通话上下文（一次通话内有效） ====================

  /// 对端 userId
  String? _peerId;

  /// 当前通话房间号（不透明 uuid）：主叫生成、被叫从 INVITING 帧回读；入房/帧归属都用它，不再按 userId 推算。
  String? _roomId;

  /// 主叫 userId（记录视角）：通话记录体的 `initiatorId` 决定对端把「已取消/未接听」
  /// 渲染成主叫还是被叫视角，被叫发接听/拒绝时也必须回填**原主叫**。
  String? _callInitiatorId;

  /// 本方是否为主叫
  bool _isInitiator = false;

  /// 是否视频通话（否则为语音）
  bool _isVideo = true;

  /// 是否已入房（决定收尾时要不要向 im-live 发 leave）
  bool _joined = false;

  Timer? _ringTimer;
  Timer? _connectTimer;
  StreamSubscription<List<String>>? _participantsSub;

  // ==================== 阶段2 权威状态机（call.state 镜像） ====================

  /// 收到首帧 call.state 即认定服务端接管了呼叫超时（振铃 35s / 接通 15s 由 im-live
  /// 统一裁决并下发 ENDED），本地两个定时器随即撤销；只留一个「长时间收不到任何帧」
  /// 的看门狗兜底 UI（不回发任何意图——真相在服务端，本地只负责别挂死）。
  bool _serverAuthoritative = false;

  static const Duration _stateWatchdogTimeout = Duration(seconds: 45);
  static const Duration _stateSyncGrace = Duration(seconds: 8);
  Timer? _stateWatchdog;

  /// 看门狗两段式自救：首次到期先发 STATE_SYNC 拉权威快照（断线重连丢帧的自救），
  /// 宽限后仍无帧才收尾。收到任何帧即恢复自救额度。
  bool _stateSyncTried = false;

  /// call.state 乱序防护游标：seq 在 callId 内单调，换 callId 重置。
  String _lastStateCallId = '';
  int _lastStateSeq = 0;

  /// 已为哪通电话弹过来电 UI / 发过振铃回执（幂等，重复帧不再弹）
  String _incomingNotifiedCallId = '';

  /// 是否处于振铃阶段（outgoing/incoming）
  bool get _isRinging =>
      callStatus.value == CallStatus.outgoing ||
      callStatus.value == CallStatus.incoming;

  // ==================== 主叫 ====================

  /// 发起通话（[isVideo] 缺省视频）。返回是否成功发起。
  Future<bool> initiateCall(Friend friend, {bool isVideo = true}) async {
    if (callStatus.value != CallStatus.idle) {
      showInfo('call.busy'.tr);
      return false;
    }

    // 主叫生成自描述房间号（call-p2p-<media>-<uuid>），随 START 上行；被叫从 INVITING 帧回读
    _roomId = newP2PRoomId(isVideo: isVideo);
    _beginCall(
      peerId: friend.friendId,
      initiatorId: userId.value,
      isInitiator: true,
      isVideo: isVideo,
      friend: friend,
      status: CallStatus.outgoing,
    );

    // 1. 通过 IM 主长连接（WS）投递呼叫邀请，让对方振铃
    if (!_ws.isConnected) {
      showError('call.no_network'.tr);
      _teardown();
      return false;
    }
    _sendCallSignal(_buildCallSignal(
      toId: friend.friendId,
      callType:
          isVideo ? CallType.rtcStartVideoCall : CallType.rtcStartAudioCall,
    ));

    // 2. 控制面先行：不在此立即入房，等收到首个 INVITING 帧（服务端已建权威会话）再入媒体房——
    //    入会鉴权按会话参与者判定，会话不存在会被拒（见 handleCallState 的 inviting 分支）。
    _armRingTimer();
    _navigateToCallPage(friend.friendId, isInitiator: true);
    return true;
  }

  // ==================== 被叫 ====================

  /// 接受来电
  Future<void> acceptCall(String fromId) async {
    if (callStatus.value != CallStatus.incoming) return;
    if (!_ws.isConnected) {
      _fail('call.no_network'.tr);
      return;
    }
    _cancelRingTimer();
    callStatus.value = CallStatus.connecting;

    _sendCallSignal(
        _buildCallSignal(toId: fromId, callType: CallType.rtcAccept));

    // 进与主叫同一房间（房间号来自 INVITING 帧、已存 _roomId）
    await _joinRoom();
    _armConnectTimer();
    _navigateToCallPage(fromId, isInitiator: false);
  }

  /// 拒绝来电
  Future<void> rejectCall(String fromId) async {
    await _sendSignal(fromId, CallType.rtcReject, result: CallResult.rejected);
    _teardown(reason: CallLeaveReason.reject);
    Get.log('✅ 已拒绝通话');
  }

  // ==================== 结束 ====================

  /// 取消通话（主叫在对方接听前撤回）
  Future<void> cancelCall(String toId) async {
    await _sendSignal(toId, CallType.rtcCancel, result: CallResult.canceled);
    _teardown(reason: CallLeaveReason.cancel);
    Get.log('✅ 已取消通话');
  }

  /// 挂断通话（已接通后结束）
  Future<void> hangupCall(String toId) async {
    await _sendSignal(toId, CallType.rtcHangup, result: CallResult.completed);
    _teardown(reason: CallLeaveReason.hangup);
    Get.log('✅ 已挂断通话');
  }

  // ==================== 收到对端信令 ====================

  /// 处理服务端权威状态帧 call.state（阶段2）：本地状态是它的镜像。
  ///
  /// 来电唤起（INVITING/RINGING + 非自己发起）、接通推进（ESTABLISHING/ACTIVE）、
  /// 终态收敛（ENDED 按 endReason 提示并收尾）都以帧为准；乱序帧按 (callId, seq) 丢弃。
  Future<void> handleCallState(CallStateFrame frame) async {
    // seq 按 callId 单调：旧帧（推送乱序/重复）直接丢弃，换 callId 重置游标
    if (frame.callId == _lastStateCallId && frame.seq <= _lastStateSeq) {
      Get.log('丢弃过期 call.state 帧: callId=${frame.callId}, seq=${frame.seq}');
      return;
    }
    _lastStateCallId = frame.callId;
    _lastStateSeq = frame.seq;

    if (!_serverAuthoritative) {
      _serverAuthoritative = true;
      _cancelRingTimer();
      _cancelConnectTimer();
    }
    _stateSyncTried = false; // 有帧进来 = 链路活着，自救额度恢复

    final isCallee =
        frame.initiatorId.isNotEmpty && frame.initiatorId != userId.value;

    // 陈旧来电防御：断线重连后可能收到积压的历史 INVITING/RINGING（服务端振铃至多 35s）。
    // 超时效的来电帧只可能属于早已结束的通话——忽略，否则会弹陈旧来电横幅/劫持本地状态
    // （表现为之后拨打「一打就忙线」）。窗口 90s：容忍常见时钟偏差，仍拦得住积压帧。
    final staleCheckRinging = frame.sessionState == CallSessionState.inviting ||
        frame.sessionState == CallSessionState.ringing;
    if (staleCheckRinging && frame.timestamp > 0) {
      final ageMs = DateTime.now().millisecondsSinceEpoch - frame.timestamp;
      if (ageMs > 90000) {
        Get.log('忽略陈旧来电帧: callId=${frame.callId}, ageMs=$ageMs');
        return;
      }
    }

    // —— 帧归属：一次只镜像一通电话 ——
    // 服务端帧按「人」下发而非按「通话」：忙线即拒等场景会收到**别的通话**的帧，
    // 别的通话的 ENDED 绝不能把当前通话拆了。振铃类外部帧交忙线分支自动回拒。
    final currentRoomId = _roomId;
    if (callStatus.value != CallStatus.idle && currentRoomId != null) {
      if (frame.roomId != currentRoomId) {
        if (isCallee &&
            (frame.sessionState == CallSessionState.inviting ||
                frame.sessionState == CallSessionState.ringing)) {
          await _onIncomingCallState(frame); // 忙线分支：自动回拒，不打扰当前通话
        }
        return;
      }
    }

    // 通话中切到语音（任一方发起，帧为准）：关摄像头、切语音布局；CDR/气泡随帧落语音口径
    if (frame.mediaType == CallMediaKind.voice && isVideoCall.value) {
      isVideoCall.value = false;
      _isVideo = false;
      unawaited(Get.find<LiveKitCallService>().setCameraEnabled(false));
    }

    switch (frame.sessionState) {
      case CallSessionState.inviting:
      case CallSessionState.ringing:
        if (frame.sessionState == CallSessionState.ringing && !isCallee) {
          peerRinging.value = true; // 对方来电 UI 已弹出
        }
        _armStateWatchdog();
        if (isCallee) {
          await _onIncomingCallState(frame);
        } else if (!_joined) {
          // 主叫收到首个 INVITING/RINGING = 服务端已建权威会话，此时才入媒体房（会话级鉴权要会话已存在）
          await _joinRoom();
        }
        break;
      case CallSessionState.establishing:
      case CallSessionState.active:
        // 多端收铃协同（对齐微信）：本机还在振铃、通话却已进入接通链路 → 其他设备接的，
        // 收起来电横幅并静默收尾；这通电话后续的 ENDED 因 status 已归 idle 而自动静默。
        if (callStatus.value == CallStatus.incoming) {
          Get.closeCurrentSnackbar();
          showInfo('call.answered_elsewhere'.tr);
          _teardown();
          break;
        }
        if (frame.sessionState == CallSessionState.establishing) {
          _armStateWatchdog();
          // 对方已接（或本端 accept 已被受理）：等媒体会合，超时收敛归服务端
          if (callStatus.value == CallStatus.outgoing) {
            callStatus.value = CallStatus.connecting;
          }
        } else {
          _cancelStateWatchdog();
          if (callStatus.value != CallStatus.idle &&
              callStatus.value != CallStatus.connected) {
            callStatus.value = CallStatus.connected;
          }
        }
        break;
      case CallSessionState.ended:
        _cancelStateWatchdog();
        _incomingNotifiedCallId = '';
        _onServerEnded(frame);
        break;
    }
  }

  /// 被叫收到 INVITING/RINGING 帧：弹来电 UI（幂等）并回执 709，驱动服务端 INVITING→RINGING。
  Future<void> _onIncomingCallState(CallStateFrame frame) async {
    if (_incomingNotifiedCallId == frame.callId) return;

    // 忙线：正在通话中又来电 → 自动回拒（忙），不打扰当前通话
    if (callStatus.value != CallStatus.idle) {
      _incomingNotifiedCallId = frame.callId;
      await _sendSignal(frame.initiatorId, CallType.rtcReject,
          result: CallResult.rejected);
      return;
    }
    _incomingNotifiedCallId = frame.callId;

    // 被叫从 INVITING 帧回读不透明房间号（主叫生成），入房/回执都用它
    _roomId = frame.roomId;
    _beginCall(
      peerId: frame.initiatorId,
      initiatorId: frame.initiatorId,
      isInitiator: false,
      isVideo: frame.mediaType != CallMediaKind.voice,
      status: CallStatus.incoming,
    );
    // 振铃回执：告知状态机来电 UI 已弹出（尽力而为；超时兜底在服务端）
    await _sendSignal(frame.initiatorId, CallType.rtcRinging);

    final response = await apiService.getFriendInfo({
      'fromId': userId.value,
      'toId': frame.initiatorId,
    });
    handleApiResponse(response, onSuccess: (friend) {
      currentCallFriend.value = friend;
      VideoCallSnackbar.show(
        avatar: friend.avatar ?? '',
        username: friend.name,
        onAccept: () => acceptCall(frame.initiatorId),
        onReject: () => rejectCall(frame.initiatorId),
      );
    });
  }

  /// ENDED 帧：按权威 endReason 提示并收尾。不再回发任何意图——裁决已在服务端完成。
  void _onServerEnded(CallStateFrame frame) {
    if (callStatus.value == CallStatus.idle && !_joined) return;

    // 还在振铃：先收起来电横幅（主叫取消/振铃超时时它不会自己消失），再走提示
    if (callStatus.value == CallStatus.incoming) {
      Get.closeCurrentSnackbar();
    }

    final isCallee = frame.initiatorId != userId.value;
    final result = CallResult.fromCode(frame.endReason);
    final (message, event, reason) = switch (result) {
      CallResult.rejected => (
          'call.rejected'.tr,
          'call_reject',
          CallLeaveReason.reject
        ),
      // 忙线只会到达主叫（被叫端这帧属外部通话、被归属守卫忽略）
      CallResult.busy => (
          'call.busy_peer'.tr,
          'call_reject',
          CallLeaveReason.reject
        ),
      CallResult.canceled => (
          isCallee ? 'call.canceled'.tr : 'call.ended'.tr,
          'call_cancel',
          CallLeaveReason.cancel
        ),
      CallResult.noAnswer => (
          isCallee ? 'call.missed'.tr : 'call.no_answer'.tr,
          'call_cancel',
          CallLeaveReason.cancel
        ),
      CallResult.failed => (
          'call.connect_timeout'.tr,
          'call_hangup',
          CallLeaveReason.hangup
        ),
      _ => ('call.ended'.tr, 'call_hangup', CallLeaveReason.hangup),
    };
    showInfo(message);
    Get.find<EventBus>().emit(event, {'fromId': frame.initiatorId});
    _teardown(reason: reason);
  }

  void _armStateWatchdog([Duration? timeout]) {
    _cancelStateWatchdog();
    _stateWatchdog = Timer(timeout ?? _stateWatchdogTimeout, () {
      if (callStatus.value == CallStatus.connected ||
          callStatus.value == CallStatus.idle) {
        return;
      }
      final peer = _peerId;
      if (!_stateSyncTried && peer != null) {
        // 第一段：向服务端要一次权威快照（重发不递增 seq，客户端游标天然幂等）
        _stateSyncTried = true;
        Get.log('⚠️ 权威状态帧长时间未更新，请求 STATE_SYNC 自救');
        _sendSignal(peer, CallType.rtcStateSync);
        _armStateWatchdog(_stateSyncGrace);
        return;
      }
      Get.log('⚠️ STATE_SYNC 后仍无帧，本地兜底收尾');
      // 还在振铃：来电横幅不会自己消失，兜底收尾时一并收起
      if (callStatus.value == CallStatus.incoming) {
        Get.closeCurrentSnackbar();
      }
      showInfo('call.connect_timeout'.tr);
      Get.find<EventBus>().emit('call_hangup', {'fromId': _peerId});
      _teardown(reason: CallLeaveReason.hangup);
    });
  }

  /// 发起「切到语音」（712，对齐微信）：只发意图，本地降级等权威帧统一切换（对端同步）。
  Future<void> switchToVoice() async {
    final peer = _peerId;
    if (peer == null || !isVideoCall.value) return;
    await _sendSignal(peer, CallType.rtcSwitchToVoice);
  }

  void _cancelStateWatchdog() {
    _stateWatchdog?.cancel();
    _stateWatchdog = null;
  }

  /// 处理视频通话消息（来自 IM 主连接的 VIDEO_MESSAGE；旧 relay 链路，flag 关时的兼容路径）
  Future<void> handleCallMessage(MessageVideoCallDto dto) async {
    switch (CallType.fromCode(dto.type)) {
      case CallType.rtcStartAudioCall:
        await _handleIncomingCall(dto, isVideo: false);
        break;
      case CallType.rtcStartVideoCall:
        await _handleIncomingCall(dto, isVideo: true);
        break;
      case CallType.rtcAccept:
        _handleCallAccepted(dto);
        break;
      case CallType.rtcReject:
        _handleRemoteEnd(dto, 'call.rejected'.tr, 'call_reject',
            reason: CallLeaveReason.reject);
        break;
      case CallType.rtcCancel:
        _handleRemoteEnd(dto, _isRinging ? 'call.canceled'.tr : 'call.ended'.tr,
            'call_cancel',
            reason: CallLeaveReason.cancel);
        break;
      case CallType.rtcHangup:
        _handleRemoteEnd(dto, 'call.ended'.tr, 'call_hangup',
            reason: CallLeaveReason.hangup);
        break;
      case CallType.rtcFailed:
      case CallType.rtcOffline:
        _handleRemoteEnd(dto, 'call.peer_offline'.tr, 'call_hangup',
            reason: CallLeaveReason.hangup);
        break;
      default:
        Get.log('⚠️ 未知的通话消息类型: ${dto.type}');
    }
  }

  /// 来电
  Future<void> _handleIncomingCall(MessageVideoCallDto dto,
      {required bool isVideo}) async {
    // 后端会把通话邀请回显给发送方本人（多端同步用）。主叫收到自己的回显时若走下面的忙线分支，
    // 会给自己回一条 rtcReject，这条 reject 再派发回自己 → _handleRemoteEnd → _teardown，
    // 恰好在 join 后 ~45ms 把 /live 拆掉（表现为 peak=1、收不到 mediaSession、摄像头不开）。
    // 自己发起的邀请回显一律忽略；只有真正的被叫（fromId≠自己）才继续走来电流程。
    if (dto.fromId == userId.value) {
      return;
    }
    // 忙线：正在通话中又来电 → 自动回拒（忙），不打扰当前通话
    if (callStatus.value != CallStatus.idle) {
      _sendCallSignal({
        'fromId': userId.value,
        'toId': dto.fromId,
        'type': CallType.rtcReject.code,
        'messageType': MessageType.videoMessage.code,
        'messageContentType': MessageContentType.callRecord.code,
        'messageTempId': 'call-busy-${DateTime.now().millisecondsSinceEpoch}',
        'messageTime': DateTime.now().millisecondsSinceEpoch,
        'messageBody': {
          'callMediaType': CallMediaType.video.code,
          'initiatorId': dto.fromId,
          'callResult': CallResult.rejected.code,
        },
      });
      return;
    }

    _beginCall(
      peerId: dto.fromId,
      initiatorId: dto.fromId,
      isInitiator: false,
      isVideo: isVideo,
      status: CallStatus.incoming,
    );
    _armRingTimer();

    final response = await apiService.getFriendInfo({
      'fromId': userId.value,
      'toId': dto.fromId,
    });
    handleApiResponse(response, onSuccess: (friend) {
      currentCallFriend.value = friend;
      VideoCallSnackbar.show(
        avatar: friend.avatar ?? '',
        username: friend.name,
        onAccept: () => acceptCall(dto.fromId),
        onReject: () => rejectCall(dto.fromId),
      );
    });
  }

  /// 主叫收到「对方已接受」：进入接通中，等房间事件确认真正接通
  /// （媒体订阅由 LiveKit SDK 自动完成，无需再通知媒体层）
  void _handleCallAccepted(MessageVideoCallDto dto) {
    if (callStatus.value != CallStatus.outgoing) return;
    _cancelRingTimer();
    callStatus.value = CallStatus.connecting;
    _armConnectTimer();
  }

  /// 对端结束通话（拒绝/取消/挂断/离线）：统一收尾并通知媒体层关闭页面
  void _handleRemoteEnd(
    MessageVideoCallDto dto,
    String message,
    String event, {
    required String reason,
  }) {
    if (callStatus.value == CallStatus.idle) return;
    showInfo(message);
    Get.find<EventBus>().emit(event, dto);
    _teardown(reason: reason);
  }

  // ==================== 房间/超时/收尾 ====================

  /// 加入通话房间（房间号已存 _roomId：主叫生成 / 被叫从帧回读），并开始监听成员变化。
  Future<void> _joinRoom() async {
    final roomId = _roomId;
    if (roomId == null || roomId.isEmpty) {
      Get.log('⚠️ 无房间号，跳过入房');
      return;
    }
    await _signaling.join(
      roomId,
      mediaType: _isVideo ? CallMediaKind.video : CallMediaKind.voice,
    );
    _joined = true;
    _watchParticipants();
  }

  /// 以 im-live 房间成员变化驱动「已接通 / 对端离开」——比单条 accept 消息更可靠。
  void _watchParticipants() {
    _participantsSub?.cancel();
    _participantsSub = _signaling.participants.listen((users) {
      final peer = _peerId;
      if (peer == null) return;
      final peerIn = users.contains(peer);

      if (peerIn &&
          (callStatus.value == CallStatus.outgoing ||
              callStatus.value == CallStatus.connecting)) {
        // 对端进房 = 真正接通
        _cancelRingTimer();
        _cancelConnectTimer();
        callStatus.value = CallStatus.connected;
      } else if (!peerIn && callStatus.value == CallStatus.connected) {
        // 已接通后对端离开房间 = 对方挂断/掉线
        showInfo('call.ended'.tr);
        Get.find<EventBus>().emit('call_hangup', {'fromId': peer});
        _teardown(reason: CallLeaveReason.hangup);
      }
    });
  }

  void _armRingTimer() {
    if (_serverAuthoritative) return; // 超时归服务端裁决，本地不再武装
    _cancelRingTimer();
    _ringTimer = Timer(_ringTimeout, _onRingTimeout);
  }

  void _cancelRingTimer() {
    _ringTimer?.cancel();
    _ringTimer = null;
  }

  void _onRingTimeout() {
    final peer = _peerId;
    if (peer == null) return;
    if (_isInitiator) {
      // 主叫无应答：等同取消，落「未接听」
      showInfo('call.no_answer'.tr);
      _sendSignal(peer, CallType.rtcCancel, result: CallResult.noAnswer);
      _teardown(reason: CallLeaveReason.cancel);
    } else {
      // 被叫未接：收起来电（主叫的取消/超时也会到），落未接由主叫侧生成
      showInfo('call.missed'.tr);
      _teardown(reason: CallLeaveReason.reject);
    }
  }

  void _armConnectTimer() {
    if (_serverAuthoritative) return; // 超时归服务端裁决，本地不再武装
    _cancelConnectTimer();
    _connectTimer = Timer(_connectTimeout, _onConnectTimeout);
  }

  void _cancelConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer = null;
  }

  void _onConnectTimeout() {
    if (callStatus.value != CallStatus.connecting) return;
    _fail('call.connect_timeout'.tr);
  }

  /// 接通失败：通知对端并收尾。
  void _fail(String message) {
    final peer = _peerId;
    showInfo(message);
    if (peer != null) {
      _sendSignal(peer, CallType.rtcHangup, result: CallResult.noAnswer);
    }
    _teardown(reason: CallLeaveReason.hangup);
  }

  /// 幂等收尾：取消定时器/订阅、离开房间、复位状态。所有退出路径都经此。
  void _teardown({String? reason}) {
    if (callStatus.value == CallStatus.idle && !_joined) return; // 幂等
    callStatus.value = CallStatus.ending;

    _cancelRingTimer();
    _cancelConnectTimer();
    _cancelStateWatchdog();
    _serverAuthoritative = false;
    _participantsSub?.cancel();
    _participantsSub = null;

    if (_joined) {
      _signaling.leave(reason: reason ?? CallLeaveReason.hangup);
    }
    _signaling.disconnect();

    _joined = false;
    _peerId = null;
    _roomId = null;
    _callInitiatorId = null;
    _isInitiator = false;
    currentCallFriend.value = null;
    peerRinging.value = false;
    isInCall.value = false;
    callStatus.value = CallStatus.idle;
  }

  // ==================== 辅助 ====================

  /// 建立一次通话的上下文与初始状态。
  void _beginCall({
    required String peerId,
    required String initiatorId,
    required bool isInitiator,
    required bool isVideo,
    required CallStatus status,
    Friend? friend,
  }) {
    _peerId = peerId;
    _callInitiatorId = initiatorId;
    _isInitiator = isInitiator;
    _isVideo = isVideo;
    _joined = false;
    currentCallFriend.value = friend;
    peerRinging.value = false;
    isVideoCall.value = isVideo;
    isInCall.value = true;
    callStatus.value = status;
  }

  void _navigateToCallPage(String friendId, {required bool isInitiator}) {
    Get.toNamed(
      '${Routes.HOME}${Routes.VIDEO_CALL}',
      arguments: {
        'userId': userId.value,
        'friendId': friendId,
        'isInitiator': isInitiator,
        // 语音通话不开摄像头（页面据此决定权限申请与本地轨道发布）
        'isVideo': _isVideo,
      },
    );
  }

  /// 发送一条通话信令（经 WS 尽力而为——收尾流程不应被信令失败阻断）。
  Future<void> _sendSignal(String toId, CallType type,
      {CallResult? result}) async {
    _sendCallSignal(
      _buildCallSignal(toId: toId, callType: type, callResult: result),
    );
  }

  /// 构建 IMVideoMessage 载荷（字段/校验对齐后端 `VideoMessageSendDto`）。
  Map<String, dynamic> _buildCallSignal({
    required String toId,
    required CallType callType,
    CallResult? callResult,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final fromId = userId.value;
    return {
      'fromId': fromId,
      'toId': toId,
      // 房间号不透明，须随每条信令上行（服务端据此定位权威会话；不再由服务端按参与者推算）
      'roomId': _roomId,
      'type': callType.code,
      'messageType': MessageType.videoMessage.code,
      'messageContentType': MessageContentType.callRecord.code,
      'messageTempId': 'call-${callType.code}-$now-${fromId.hashCode.abs()}',
      'messageTime': now,
      'messageBody': {
        'callMediaType':
            _isVideo ? CallMediaType.video.code : CallMediaType.voice.code,
        // 发起人未知（如冷启动后收到挂断）时回退为自己，至少不为空
        'initiatorId': _callInitiatorId ?? fromId,
        if (callResult != null) 'callResult': callResult.code,
      },
    };
  }

  @override
  void onClose() {
    _teardown();
    super.onClose();
  }
}
