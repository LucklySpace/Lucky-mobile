import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../config/app_config.dart';
import '../models/call_session.dart';
import '../controller/user_controller.dart';

/// 通话信令客户端：连 im-live 的 `/live` WebSocket。
///
/// 与 IM 主长连接（im-connect 的 `/im`）是**两条独立连接**——通话房间的成员管理、媒体会话签发、
/// 心跳都在这条上，IM 主连接只负责投递呼叫邀请（VIDEO_MESSAGE/1002）。
///
/// 鉴权下沉在 im-live 的握手 handler（网关对 `/live` 放行），而 WebSocket 不能自定义 header，
/// 所以 token 只能走 query —— 与 IM 主连接同一口径。
///
/// 生命周期：[connect] → [join] → （收到 mediaSession，由上层按 provider 起媒体）→ [leave] → [disconnect]
class CallSignalingService extends GetxService {
  static CallSignalingService get to => Get.find();

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Timer? _heartbeatTimer;

  String? _roomId;
  bool _manualClose = false;

  /// 收到的信令流（join/leave/update/mediaSession/heartbeat…）
  final _signals = StreamController<CallSignal>.broadcast();

  Stream<CallSignal> get signals => _signals.stream;

  /// 服务端下发的媒体会话（join 后由服务端主动签发）
  final Rxn<MediaSession> mediaSession = Rxn<MediaSession>();

  /// 房间当前成员
  final RxList<String> participants = <String>[].obs;

  final RxBool isConnected = false.obs;

  String? get roomId => _roomId;

  /// 心跳间隔：im-live 的 `netty.config.heartBeatTime` 同样是 30s 空闲检测，
  /// 与 IM 主连接同一口径，留 2× 容错。
  static const Duration _heartbeatInterval = Duration(seconds: 15);

  @override
  void onClose() {
    disconnect();
    _signals.close();
    super.onClose();
  }

  /// 建立信令连接（幂等：已连接则直接返回）
  Future<bool> connect() async {
    if (isConnected.value) return true;

    final token = Get.find<UserController>().token.value;
    if (token.isEmpty) {
      Get.log('❌ 通话信令连接失败: 缺少 token');
      return false;
    }

    _manualClose = false;
    try {
      final uri = Uri.parse(AppConfig.liveWsServer)
          .replace(queryParameters: {'token': token});
      Get.log('📞 连接通话信令: ${uri.replace(queryParameters: const {})}');

      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      _subscription = channel.stream.listen(
        _onMessage,
        onError: (Object e) {
          Get.log('❌ 通话信令错误: $e');
          _teardown();
        },
        onDone: () {
          Get.log('🔌 通话信令已断开');
          _teardown();
        },
        cancelOnError: false,
      );

      await channel.ready;
      isConnected.value = true;
      Get.log('✅ 通话信令已连接');
      return true;
    } catch (e) {
      Get.log('❌ 通话信令握手失败: $e');
      _teardown();
      return false;
    }
  }

  /// 加入房间。服务端会在 join 后主动下发 mediaSession。
  ///
  /// [roomId] 1:1 通话用 [newP2PRoomId] 生成的 `call-p2p-<media>-<uuid>`（主叫生成、被叫从帧回读），群通话用 `call-group-<groupId>-<uuid>`。
  /// 房间号只用于定位；能否入会由服务端在签发 LiveKit token 前按私聊参与者 / 群成员身份校验。
  Future<void> join(String roomId,
      {String mediaType = CallMediaKind.video}) async {
    if (!await connect()) return;

    _roomId = roomId;
    _send(CallSignal(
      type: CallSignalType.join,
      roomId: roomId,
      userId: Get.find<UserController>().userId.value,
      mediaType: mediaType,
    ));
    _startHeartbeat();
  }

  /// 离开房间。
  ///
  /// [reason] 必须给（hangup/cancel/reject）——服务端据此生成通话记录气泡的
  /// 「已挂断 / 已取消 / 已拒绝」，缺省会落成普通结束。
  void leave({required String reason}) {
    final roomId = _roomId;
    if (roomId == null) return;

    _send(CallSignal(
      type: CallSignalType.leave,
      roomId: roomId,
      userId: Get.find<UserController>().userId.value,
      reason: reason,
    ));

    _stopHeartbeat();
    _roomId = null;
    mediaSession.value = null;
    participants.clear();
  }

  /// 房内自定义信令，服务端转发给房内其他成员（不含自己）
  void sendSignal(String body) {
    final roomId = _roomId;
    if (roomId == null) return;
    _send(CallSignal(
      type: CallSignalType.signal,
      roomId: roomId,
      userId: Get.find<UserController>().userId.value,
      body: body,
    ));
  }

  /// 状态更新广播（如静音/开关摄像头）
  void sendUpdate(String body) {
    final roomId = _roomId;
    if (roomId == null) return;
    _send(CallSignal(
      type: CallSignalType.update,
      roomId: roomId,
      userId: Get.find<UserController>().userId.value,
      body: body,
    ));
  }

  void disconnect() {
    _manualClose = true;
    _stopHeartbeat();
    _subscription?.cancel();
    _subscription = null;
    try {
      _channel?.sink.close();
    } catch (_) {
      // 关闭时的异常无需处理
    }
    _channel = null;
    _roomId = null;
    isConnected.value = false;
    mediaSession.value = null;
    participants.clear();
  }

  // ==================== 内部 ====================

  void _send(CallSignal signal) {
    final channel = _channel;
    if (channel == null || !isConnected.value) {
      Get.log('⚠️ 通话信令未连接，丢弃: type=${signal.type}');
      return;
    }
    try {
      channel.sink.add(jsonEncode(signal.toJson()));
    } catch (e) {
      Get.log('❌ 发送通话信令失败: $e');
    }
  }

  void _onMessage(dynamic raw) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return;

      final signal = CallSignal.fromJson(Map<String, dynamic>.from(decoded));

      switch (signal.type) {
        case CallSignalType.mediaSession:
          mediaSession.value = signal.mediaSession;
          Get.log('🎬 收到媒体会话: provider=${signal.mediaSession?.provider}');
          break;
        case CallSignalType.join:
        case CallSignalType.leave:
        case CallSignalType.update:
          participants.value = signal.userIds;
          break;
        case CallSignalType.heartbeat:
          // heartbeat_ack，无需处理
          break;
      }

      _signals.add(signal);
    } catch (e) {
      Get.log('❌ 解析通话信令失败: $e');
    }
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      final roomId = _roomId;
      if (roomId == null) return;
      _send(CallSignal(
        type: CallSignalType.heartbeat,
        roomId: roomId,
        userId: Get.find<UserController>().userId.value,
      ));
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _teardown() {
    _stopHeartbeat();
    isConnected.value = false;
    _channel = null;
    if (!_manualClose) {
      // 通话中信令断开：上层据 isConnected 决定是否结束通话，这里不自动重连——
      // 通话是短时会话，静默重连反而会让 UI 与房间状态脱节。
      Get.log('⚠️ 通话信令意外断开');
    }
  }
}
