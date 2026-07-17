import 'dart:async';

import 'package:get/get.dart';

import '../../../constants/app_message.dart';
import '../../../routes/app_routes.dart';
import '../../models/call_session.dart';
import '../../models/friend.dart';
import '../../models/message_receive.dart';
import '../../services/call_signaling_service.dart';
import '../../services/event_bus_service.dart';
import '../../services/websocket_service.dart';
import '../../ui/widgets/video/video_call_snackbar.dart';
import 'chat_base_controller.dart';

/// 聊天视频通话控制器
///
/// 通话链路分两条：
/// 1. **呼叫邀请**走 IM 主长连接的 VIDEO_MESSAGE(1002) 信封（HTTP 上行 `/api/message/media/video`），
///    body.type 是 [CallType]（700-708）——负责振铃、接听、拒绝、取消、挂断的意图传递。
/// 2. **房间与媒体**走 im-live 的 `/live` 信令（[CallSignalingService]）——加入房间后服务端下发
///    `mediaSession`，客户端按 provider（livekit / srs）起媒体；离开时带 reason，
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
///    `mediaSession`，客户端按 provider（livekit / srs）起媒体。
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

    // 2. 主叫先进房间等待——被叫接听后进同一房间
    await _joinRoom(friend.friendId);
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

    _sendCallSignal(_buildCallSignal(toId: fromId, callType: CallType.rtcAccept));

    // 进主叫已在的同一房间（房间号双方各自算得一致）
    await _joinRoom(fromId);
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

  /// 处理视频通话消息（来自 IM 主连接的 VIDEO_MESSAGE）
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
        _handleRemoteEnd(dto, _isRinging ? 'call.canceled'.tr : 'call.ended'.tr, 'call_cancel',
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
  void _handleCallAccepted(MessageVideoCallDto dto) {
    if (callStatus.value != CallStatus.outgoing) return;
    _cancelRingTimer();
    callStatus.value = CallStatus.connecting;
    _armConnectTimer();
    // 通知媒体层（SRS 手工拉流路径依赖此事件；LiveKit 下 SDK 自动订阅）
    Get.find<EventBus>()
        .emit('call_accept', {'fromId': dto.fromId, 'toId': userId.value});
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

  /// 加入通话房间（1:1 房间号由双方各自算出，无需协商），并开始监听成员变化。
  Future<void> _joinRoom(String peerId) async {
    final roomId = buildP2PRoomId(userId.value, peerId);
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
    _participantsSub?.cancel();
    _participantsSub = null;

    if (_joined) {
      _signaling.leave(reason: reason ?? CallLeaveReason.hangup);
    }
    _signaling.disconnect();

    _joined = false;
    _peerId = null;
    _callInitiatorId = null;
    _isInitiator = false;
    currentCallFriend.value = null;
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
