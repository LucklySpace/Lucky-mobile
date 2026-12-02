import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_im/exceptions/app_exception.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';

import 'chat/chat_message_controller.dart';
import 'package:get_storage/get_storage.dart';

import '../../constants/app_message.dart';
import '../../proto/im_connect.pb.dart';
import '../../proto/im_connect_json.dart';
import '../../routes/app_routes.dart';
import '../../utils/rsa.dart';
import '../../utils/installation_identity.dart';
import '../../utils/user_scoped_storage.dart';
import '../../utils/slider_captcha.dart';
import '../core/base/base_controller.dart';
import '../core/handlers/error_handler.dart';
import '../models/auth.dart';
import '../models/call_session.dart';
import '../models/message_receive.dart';
import '../models/user.dart';
import '../core/auth/auth_events.dart';
import '../services/business_notification.dart';
import '../services/client_config_store.dart';
import '../services/event_bus_service.dart';
import '../services/push_notification_service.dart';
import '../services/upload_service.dart';
import '../services/websocket_service.dart';
import '../services/ws_request_registry.dart';
import 'chat_controller.dart';
import 'contact_controller.dart';
import 'device_controller.dart';

/// 用户控制器：管理用户认证、存储、WebSocket 连接
class UserController extends BaseController with WidgetsBindingObserver {
  // 单例访问
  static UserController get to => Get.find();

  // ---------- 常量定义（配置/固定值） ----------
  static const _keyUserId = 'userId';
  static const _keyToken = 'token';
  static const _keyRefreshToken = 'refreshToken';
  static const _keyWsEndpoints = 'wsEndpoints';
  static const _keyWsRegion = 'wsRegion';
  // 用户资料按 userId 分桶缓存：冷启动/会话恢复时即时水合，避免 getUserInfo 返回前头部闪「未登录」
  static const _keyUserProfile = 'userProfile';

  // ---------- 依赖注入（外部服务/控制器） ----------
  final _storage = GetStorage();
  final _secureStorage = const FlutterSecureStorage();
  final _wsService = Get.find<WebSocketService>();
  final _eventBus = Get.find<EventBus>();
  ChatController get _chatController => Get.find<ChatController>();

  ContactController get _contactController => Get.find<ContactController>();

  DeviceController get _deviceController => Get.find<DeviceController>();

  // ---------- 响应式状态（用于界面/其他模块监听） ----------
  final RxString userId = ''.obs; // 用户 ID
  final RxString token = ''.obs; // 认证令牌
  final RxString refreshToken = ''.obs; // 刷新令牌
  final Rxn<User> userInfo = Rxn<User>(); // 用户详细信息
  // 刚裁剪好、待上传/上传中的本地头像文件：资料页据此**立即**用本地文件预览新头像，
  // 不等网络、不受远端 URL/缓存影响；上传成功(网络头像已更新)或失败(回滚)后置空。
  final Rxn<File> pendingAvatar = Rxn<File>();
  final RxBool isAppInBackground = false.obs; // 应用是否在后台

  // ---------- 非响应式字段 ----------
  static bool _hasPersistedSession = false;
  static String? _pendingToken;
  static String? _pendingRefreshToken;
  static String? _pendingUserId;
  String publicKey = ''; // RSA 公钥
  bool _gettingPublicKey = false;
  bool _connecting = false;

  /// 进行中的令牌刷新（WS 的 103 与 HTTP 的 401 可能同时触发，共享同一个 Future）
  Future<bool>? _refreshInFlight;
  StreamSubscription? _statusSubscription; // WebSocket 状态订阅

  /// 已提示过的发送失败 requestId（304 会因服务端重试重复下发，去重后只提示一次）
  final Set<String> _notifiedSendFailures = <String>{};
  static const int _maxTrackedSendFailures = 200;

  final RxBool isEditing = false.obs;

  bool get isLoggedIn => token.value.isNotEmpty && userId.value.isNotEmpty;

  /// 在 [runApp] 之前调用，用于初始路由判断；凭证在 [onInit] 同步写入控制器。
  static Future<void> bootstrapFromStorage() async {
    final storage = GetStorage();
    const secureStorage = FlutterSecureStorage();
    _pendingToken = await secureStorage.read(key: _keyToken);
    _pendingRefreshToken = await secureStorage.read(key: _keyRefreshToken);
    final storedUserId = storage.read(_keyUserId);
    _pendingUserId = storedUserId?.toString();
    _hasPersistedSession = _pendingToken != null &&
        _pendingToken!.isNotEmpty &&
        _pendingUserId != null &&
        _pendingUserId!.isNotEmpty;
  }

  static bool get hasPersistedSession => _hasPersistedSession;

  void _applyPendingCredentials() {
    if (_pendingToken != null) {
      token.value = _pendingToken!;
    }
    if (_pendingRefreshToken != null) {
      refreshToken.value = _pendingRefreshToken!;
    }
    if (_pendingUserId != null) {
      userId.value = _pendingUserId!;
    }
    _restoreWebSocketRouting();
    // userId 落定后回填客户端配置：**传入 userId**，避免在 onInit 期间 Get.find 自身触发 GetX 重入
    ClientConfigStore.hydrate(userId.value);
    // cached-first：立刻用缓存资料水合头部/我的页，避免 getUserInfo 返回前闪「未登录」
    _hydrateCachedProfile(userId.value);
    _pendingToken = null;
    _pendingRefreshToken = null;
    _pendingUserId = null;
  }

  @override
  void onInit() {
    if (_hasPersistedSession) {
      _applyPendingCredentials();
    }
    super.onInit();
    if (_hasPersistedSession) {
      // 延到首帧之后再恢复会话：startConnect 依赖 ChatController 等控制器，而它们在本控制器 onInit
      // 之后才由 binding 注册（UserController→ContactController→ChatController）。此前同步调用会
      // Get.find 不到而抛「ChatController not found」→ startConnect 中断在 getUserInfo 之前 →
      // 头部一直「未登录」、聊天不同步、被迫重新登录。凭证与缓存资料已在 _applyPendingCredentials
      // 同步水合，首帧即显示已登录态，恢复推后不影响观感。
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _tryRestoreSession());
    } else {
      _loadStoredData().then((_) => _tryRestoreSession());
    }
    _setupListeners();
    _setupStatusListener();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusSubscription?.cancel();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    Get.log('📱 AppLifecycleState 变更: $state');
    switch (state) {
      case AppLifecycleState.resumed:
        isAppInBackground.value = false;
        _handleAppResumed();
        break;
      case AppLifecycleState.paused:
        isAppInBackground.value = true;
        _handleAppPaused();
        break;
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.detached:
        break;
      default:
        break;
    }
  }

  void _handleAppResumed() {
    // 回到前台，检查并恢复连接
    if (token.isNotEmpty && userId.isNotEmpty) {
      if (_wsService.isConnected) {
        // 已连接状态下，主动同步一次消息，确保万无一失
        _chatController.fetchMessages();
      } else {
        // 断连状态下，立即重新初始化
        connectWebSocket();
      }
    }
  }

  void _handleAppPaused() {
    // 进入后台，清理非必要状态
    _chatController.currentChat.value = null;
  }

  // ====================== 认证（登录/登出） ======================

  Future<bool> login(String username, String password, String authType) async {
    try {
      Get.log('🔐 开始登录流程...');
      await logout(navigateToLogin: false);
      await _ensurePublicKey();

      if (publicKey.isEmpty) {
        throw AuthException('获取加密公钥失败，请重试');
      }

      final encryptedPassword = await RSAService.encrypt(password, publicKey);

      lastLoginChallenge = null;
      final response = await apiService.login({
        'principal': username,
        'credentials': encryptedPassword,
        'authType': authType,
        // 登录环境画像：换设备/异地登录识别的数据源（后端 LoginDto 可选字段，老版本服务端忽略）
        ..._loginDeviceProfile(),
      });

      bool success = false;
      handleApiResponse(response, onSuccess: (data) {
        // 异地/新设备：服务端返回挑战而非令牌，交回登录页走短信二次验证（verifyLogin）
        if (data.needVerify && (data.verifyTicket ?? '').isNotEmpty) {
          lastLoginChallenge = data;
          Get.log('🔐 登录触发二次验证: reason=${data.verifyReason}');
          return;
        }
        _applyLoginSuccess(data);
        success = true;
      }, onError: (code, message) {
        Get.log('❌ 登录失败: [$code] $message');
      });
      return success;
    } on AuthException {
      rethrow;
    } catch (e) {
      Get.log('❌ 登录异常: $e');
      showError(AuthException('登录失败，请稍后重试', details: e));
      return false;
    }
  }

  /// 最近一次登录返回的二次验证挑战（login 返回 false 且本字段非空时，登录页须走验证码流程）。
  LoginResponse? lastLoginChallenge;

  /// 登录二次验证（异地/新设备挑战第二步）：验证码通过后服务端补签令牌，落地与常规登录一致。
  Future<bool> verifyLogin(String ticket, String code) async {
    try {
      final response = await apiService.loginVerify(ticket, code);
      bool success = false;
      handleApiResponse(response, onSuccess: (data) {
        _applyLoginSuccess(data);
        lastLoginChallenge = null;
        success = true;
      }, onError: (code_, message) {
        Get.log('❌ 登录二次验证失败: [$code_] $message');
      });
      return success;
    } catch (e) {
      Get.log('❌ 登录二次验证异常: $e');
      showError(AuthException('验证失败，请稍后重试', details: e));
      return false;
    }
  }

  /// 登录成功统一落地（login / verifyLogin 共用）。
  void _applyLoginSuccess(LoginResponse data) {
    final endpoints = data.requireWebSocketEndpoints();
    _wsService.configureEndpoints(endpoints);
    _storage.write(_keyWsEndpoints, endpoints);
    _storage.write(_keyWsRegion, data.region ?? 'unknown');
    token.value = data.accessToken;
    userId.value = data.userId;
    // 客户端可见配置随登录下发（im_config 中 scope∈{CLIENT,BOTH}）；userId 已就绪，按用户分桶持久化
    ClientConfigStore.apply(data.clientConfig);
    if (data.refreshToken != null && data.refreshToken!.isNotEmpty) {
      refreshToken.value = data.refreshToken!;
    }
    Get.log('✅ 登录成功，用户ID: ${data.userId}');
    startConnect();
  }

  /// 登录设备画像：安装级稳定指纹（GetStorage 设备级全局键，多账号共机 = 同一设备，有意不分桶）
  /// + 平台名 + 对齐服务端 IMDeviceType 取值域的设备类型。
  Map<String, String> _loginDeviceProfile() {
    final deviceType = Platform.isAndroid
        ? 'android'
        : Platform.isIOS
            ? 'ios'
            : Platform.isMacOS
                ? 'mac'
                : Platform.isWindows
                    ? 'win'
                    : Platform.isLinux
                        ? 'linux'
                        : 'web';
    return {
      'deviceFingerprint': InstallationIdentity.value,
      'deviceName': Platform.localHostname,
      'deviceType': deviceType,
    };
  }

  /// 登出并清理本地会话。
  ///
  /// [navigateToLogin] 为 true 时跳转登录页；为 false 时仅清状态（如登录前清场）。
  Future<void> logout({bool navigateToLogin = true}) async {
    final hadToken = token.value.isNotEmpty;
    try {
      // 注销离线推送 token 须在清空登录态之前——之后请求会因 401 失败。best-effort，不阻断登出。
      if (hadToken && Get.isRegistered<PushNotificationService>()) {
        try {
          await PushNotificationService.to.unregister();
        } catch (e) {
          Get.log('⚠️ 注销推送 token 失败（继续登出）: $e');
        }
      }

      // 先同步标记未登录，避免 RouteGuestMiddleware 在存储删除完成前把登录页重定向回首页
      _hasPersistedSession = false;
      // 清客户端配置须在 userId 清空前（UserScopedStorage 按当前 userId 分桶）
      ClientConfigStore.clear();
      token.value = '';
      refreshToken.value = '';
      userId.value = '';
      userInfo.value = null;
      _pendingToken = null;
      _pendingRefreshToken = null;
      _pendingUserId = null;

      _wsService.closeSocket();
      _wsService.resetEndpoints();
      _eventBus.emit(AuthEvents.sessionCleared);

      if (hadToken) {
        try {
          await apiService.logout();
        } catch (e) {
          Get.log('⚠️ 服务端登出失败（本地已清理）: $e');
        }
      }

      await _secureStorage.delete(key: _keyToken);
      await _secureStorage.delete(key: _keyRefreshToken);
      await _storage.remove(_keyUserId);
      await _storage.remove(_keyWsEndpoints);
      await _storage.remove(_keyWsRegion);
    } catch (e) {
      showError('登出失败: $e');
    } finally {
      if (navigateToLogin) {
        Get.offAllNamed(Routes.LOGIN);
      }
    }
  }

  /// 冷启动时若已有 token，自动恢复会话并离开登录页
  Future<void> _tryRestoreSession() async {
    if (!isLoggedIn) return;
    final route = Get.currentRoute;
    final onAuthEntry = route == Routes.LOGIN || route == '/' || route.isEmpty;
    if (onAuthEntry || route == Routes.HOME) {
      Get.log('🔄 检测到已登录，自动恢复会话...');
      await startConnect();
      if (Get.currentRoute == Routes.LOGIN) {
        Get.offAllNamed(Routes.HOME);
      }
    }
  }

  void _broadcastSessionReady() {
    if (userId.isEmpty) return;
    _eventBus.emit(
      AuthEvents.sessionReady,
      AuthSessionPayload(userId: userId.value, token: token.value),
    );
  }

  Future<void> startConnect() async {
    if (userId.isEmpty || token.isEmpty) return;
    try {
      _broadcastSessionReady();

      // 上次进程被杀时残留的「发送中」消息永远不会再有结果——放回排队，
      // 由网络恢复时的队列冲刷自动重发（见 NetworkService.onOnlineRestored）。
      await _chatController.requeueStaleSending();

      await getUserInfo();
      connectWebSocket();
      await Future.wait([
        _contactController.fetchContacts(),
        _contactController.fetchFriendRequests(),
        _contactController.fetchGroups(),
        _chatController.fetchChats(),
      ], eagerError: false);
      _chatController.fetchMessages();
    } catch (e, s) {
      // 打印真实异常与栈：此前只记「初始化失败」不带 e，任何一步失败都无从诊断（例如后端不可达）
      Get.log('❌ 会话初始化失败(部分功能可能不可用): $e\n$s');
      ErrorHandler.handle('初始化失败，部分功能可能不可用', silent: true);
    }
  }

  // ====================== WebSocket 管理 ======================

  /// 初始化并建立 WebSocket 连接
  void connectWebSocket() {
    if (token.value.isEmpty || userId.value.isEmpty) return;
    // 如果已经连接或正在连接，跳过
    if (_wsService.isConnected || _connecting) return;

    _connecting = true;
    try {
      _wsService.initWebSocket(
        onOpen: () {
          Get.log('🔗 WebSocket 握手成功，开始注册设备...');
          _wsService.register(token.value);
          _connecting = false;
          // 登录且连接就绪，顺带上报离线推送 token（幂等，重连重复上报无副作用）
          if (Get.isRegistered<PushNotificationService>()) {
            PushNotificationService.to.syncTokenIfLoggedIn();
          }
        },
        onMessage: _handleWebSocketMessage,
        onError: (error) {
          Get.log('❌ WebSocket 错误: $error');
          _connecting = false;
          // 这里的重连交由 WebSocketService 内部的指数退避机制处理
        },
        uid: userId.value,
        token: token.value,
      );
    } catch (e) {
      Get.log('❌ WebSocket 初始化异常: $e');
      _connecting = false;
    }
  }

  /// 监听 WebSocket 状态变更
  void _setupStatusListener() {
    // 监听连接状态，实现自动同步逻辑
    _statusSubscription = _wsService.socketStatusStream.listen((status) {
      Get.log('📡 WebSocket 状态变更: $status');
      if (status == SocketStatus.connected) {
        // 关键逻辑：连接成功（无论是首次还是重连）后立即拉取消息
        // 这是实现“保活/消息同步”的核心
        _chatController.fetchMessages();
      }
    });
  }

  void _handleWebSocketMessage(dynamic rawData) {
    try {
      final message = _safeDecodeJson(rawData);
      if (message == null) return;

      final code = message['code'] ?? 1;
      final contentType = MessageType.fromCode(code);

      switch (contentType) {
        case MessageType.registerSuccess:
          Get.log('✅ WebSocket 注册成功，触发离线补发');
          // 拉取服务端离线消息（下行）+ 冲刷本地排队中的上行消息（WS 就绪才能发）
          _chatController.replayOfflineMessages();
          _chatController.flushOutbox();
          break;
        case MessageType.heartBeatPong:
          break;
        // 301 ACK_RESP：上行消息已被服务端受理，兑现对应的发送等待（占位置 sent）
        case MessageType.ackResp:
          _processAckResp(message);
          break;
        case MessageType.registerFailed:
          Get.log('❌ WebSocket 注册失败: ${message['message']}');
          break;
        case MessageType.heartBeatFailed:
          Get.log('⚠️ WebSocket 心跳失败: ${message['message']}');
          break;
        case MessageType.singleMessage:
        case MessageType.groupMessage:
          _processChatMessage(message['data'], envelopeMessageType: code);
          break;
        case MessageType.groupOperation:
          _chatController.handleGroupOperation(message['data']);
          break;
        case MessageType.messageOperation:
          _chatController.handleMessageOperation(message['data']);
          break;
        case MessageType.videoMessage:
          _processVideoMessage(message['data']);
          break;
        // 多端已读同步：本人任一设备已读后，服务端广播游标，其余端据此清未读
        case MessageType.readCursorUpdated:
          _chatController.applyReadCursor(message['data']);
          break;
        // 上行发送失败：服务端已放弃投递，提示用户而非静默丢弃
        case MessageType.sendFailed:
          _processSendFailed(message);
          break;
        // 业务通知：好友/群状态变更，刷新对应本地列表
        case MessageType.businessNotification:
          _processBusinessNotification(message['data']);
          break;
        case MessageType.systemNotification:
          _processSystemNotification(message['data']);
          break;
        case MessageType.forceLogout:
        case MessageType.logout:
        case MessageType.loginExpired:
          _processToLogin();
          break;
        case MessageType.refreshToken:
          _processRefreshToken();
          break;
        default:
          Get.log('⚠️ 未注册的消息处理器: code=$code');
          break;
      }
    } catch (e) {
      showError('处理 WebSocket 消息出错: $e');
    }
  }

  /// 301 ACK_RESP：上行消息已被服务端受理，兑现 [WsRequestRegistry] 里对应的等待。
  void _processAckResp(Map<String, dynamic> message) {
    final data = message['data'];
    final requestId = (data is Map ? data['requestId']?.toString() : null) ??
        message['requestId']?.toString();
    if (requestId == null || requestId.isEmpty) return;
    WsRequestRegistry.instance.resolve(requestId, data: data);
  }

  /// 304 SEND_FAILED：上行消息服务端处理失败。
  ///
  /// 注意 im-message 的上行队列会本地重试 3 次，同一 requestId 可能收到多条 304，
  /// 此处只做一次用户提示即可（重复提示无害，但按 requestId 去重更干净）。
  void _processSendFailed(Map<String, dynamic> message) {
    final data = message['data'];
    final reason = (data is Map ? data['reason']?.toString() : null) ??
        message['message']?.toString();
    final requestId = (data is Map ? data['requestId']?.toString() : null) ??
        message['requestId']?.toString();

    // 拒绝对应的发送等待（占位置 failed）；首条即可，后续重复的会因无 pending 而 no-op
    if (requestId != null && requestId.isNotEmpty) {
      WsRequestRegistry.instance.reject(requestId, message: reason);
      // connect 在消息进 MQ 时即回 ACK_RESP(301)，im-message 的业务校验(敏感词/禁言/拉黑)失败晚于 ACK，
      // 此时上面的 reject 已空操作(Completer 完成)、气泡停在「已发送」。直接按 requestId 落失败态兜住。
      if (Get.isRegistered<ChatMessageController>(tag: 'chat_message')) {
        Get.find<ChatMessageController>(tag: 'chat_message')
            .markUpstreamFailed(requestId);
      }
    }

    if (requestId != null && !_notifiedSendFailures.add(requestId)) {
      return;
    }
    if (_notifiedSendFailures.length > _maxTrackedSendFailures) {
      _notifiedSendFailures.remove(_notifiedSendFailures.first);
    }

    Get.log('❌ 消息发送失败: requestId=$requestId, reason=$reason');
    showError(reason?.isNotEmpty == true ? reason! : '消息发送失败，请重试');
  }

  /// 903 BUSINESS_NOTIFICATION：按 eventType 前缀刷新对应的本地列表
  void _processBusinessNotification(dynamic data) {
    final event = BusinessNotificationEvent.fromJson(data);
    final route = resolveBusinessNotificationRoute(event);
    if (route == null) {
      Get.log('⚠️ 无法识别的业务通知: ${event?.eventType}');
      return;
    }

    switch (route.target) {
      case BusinessNotificationTarget.newFriends:
        _contactController.fetchFriendRequests();
        break;
      case BusinessNotificationTarget.contacts:
        _contactController.fetchContacts();
        break;
      case BusinessNotificationTarget.conversations:
        // 多端同步：本人其他端改了会话（置顶/免打扰/新建/清空），刷新本地会话列表
        _chatController.fetchChats();
        break;
      case BusinessNotificationTarget.devices:
        // 本人某端登录/断开（im-connect 下发）：重拉设备列表，
        // 会话页顶部的「已登录 N 台其他设备」横幅与设备页都监听它
        _deviceController.fetchDevices();
        break;
      case BusinessNotificationTarget.self:
        // 本人多端同步：另一端改了昵称/头像，静默重拉自己的资料
        getUserInfo();
        break;
      case BusinessNotificationTarget.groups:
        _contactController.fetchGroups();
        final groupId = route.groupId;
        if (route.refreshGroupMembers && groupId != null) {
          _chatController.getGroupMembers(groupId, forceRefresh: true);
        }
        break;
    }

    // 会话标题来自会话列表，与上面的群/联系人列表是两份数据：改群名或改备注后
    // 只刷那边的话，聊天标题会一直挂着旧名字（群主改群名、其它成员标题不变即此故）。
    // 必须 full=true 回服务端：fetchChats 只读本地库，且改名不 bump sequence、增量拿不到。
    if (route.refreshChats) {
      _chatController.refreshChatsFromServer();
    }
  }

  /// 900 SYSTEM_NOTIFICATION：系统公告 / 维护通知等
  void _processSystemNotification(dynamic data) {
    if (data is! Map) return;
    final content =
        data['content']?.toString() ?? data['title']?.toString() ?? '';
    if (content.isEmpty) return;
    if (data['silent'] == true) {
      Get.log('🔕 系统通知(静默): $content');
      return;
    }
    showInfo(content);
  }

  void _processChatMessage(dynamic data, {int? envelopeMessageType}) {
    if (data == null) return;

    try {
      final parsedMessage = IMessage.fromPayload(
        data,
        envelopeMessageType: envelopeMessageType,
      );
      if (parsedMessage.messageId.isEmpty && parsedMessage.fromId.isEmpty) {
        Get.log('⚠️ 消息 payload 解析后仍为空: $data');
        return;
      }
      Get.log('接收到消息: ${parsedMessage.messageId}');
      _chatController.ingestMessage(parsedMessage);
    } catch (e, stackTrace) {
      Get.log('❌ 消息 payload 解析失败: $e');
      Get.log(stackTrace.toString());
    }
  }

  void _processVideoMessage(dynamic data) {
    if (data == null) return;
    // 阶段2 权威状态帧（server-authored，type=710）：不走旧 relay 分发，单独镜像
    if (data is Map &&
        CallType.fromCode(_asIntOrNull(data['type'])) ==
            CallType.rtcCallState) {
      final frame = CallStateFrame.tryParse(Map<String, dynamic>.from(data));
      if (frame == null) {
        Get.log('⚠️ call.state 帧不合法，丢弃: $data');
        return;
      }
      _chatController.handleCallState(frame);
      return;
    }
    final parsedMessage = MessageVideoCallDto.fromJson(data);
    _chatController.handleCallMessage(parsedMessage);
  }

  static int? _asIntOrNull(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  // ====================== API 交互 ======================

  /// 签发滑动验证码 challenge（发短信的前置步骤）
  Future<SliderCaptchaChallenge?> issueSliderCaptcha(String phone) async {
    final response = await apiService.getSliderCaptchaChallenge(phone);

    SliderCaptchaChallenge? challenge;
    handleApiResponse(response, onSuccess: (data) {
      challenge = data;
    }, onError: (code, message) {
      Get.log('❌ 签发滑动验证码失败: [$code] $message');
    });
    return challenge;
  }

  /// 发送短信验证码（须携带已通过的滑动验证证明）
  Future<bool> sendVerificationCode({
    required String phone,
    required SliderCaptchaSolution captcha,
  }) async {
    final response = await apiService.sendSms(phone: phone, captcha: captcha);

    var sent = false;
    handleApiResponse(response, onSuccess: (_) {
      sent = true;
      Get.log('✅ 验证码已发送');
    });
    return sent;
  }

  /// 确保已获取公钥；若正在获取则等待（最长 5 秒）
  Future<void> _ensurePublicKey() async {
    if (publicKey.isNotEmpty) return;
    if (_gettingPublicKey) {
      // 另一个调用正在获取，等待完成
      for (var i = 0; i < 50 && _gettingPublicKey; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      return;
    }
    await getPublicKey();
  }

  Future<void> getPublicKey() async {
    if (_gettingPublicKey) return;
    _gettingPublicKey = true;
    try {
      final response = await apiService.getPublicKey();
      handleApiResponse(response, onSuccess: (data) {
        publicKey = data['publicKey'] ?? '';
        Get.log('🔐 获取公钥成功...');
      }, showError: false);
    } finally {
      _gettingPublicKey = false;
    }
  }

  Future<void> updateUserInfo(User user) async {
    final payload = Map<String, dynamic>.from(user.toJson())
      ..['userId'] = int.tryParse(user.userId) ?? user.userId;
    final response = await apiService.updateUserInfo(payload);
    handleApiResponse(response, onSuccess: (_) async {
      await getUserInfo();
      showSuccess('资料已更新');
    });
  }

  /// 仅更新头像。
  ///
  /// 后端 `UserUpdateDto` 的 gender 是 `@NotNull(groups=Update)` 必填，所以不能只 POST 头像——
  /// 必须把当前资料整份带上、只替换 avatar，否则会 400。
  /// 此前头像上传后拿到 URL 却什么都没做（个人资料页那条 `imageUrl` 是死变量），头像根本没改成。
  Future<void> updateAvatar(String avatarUrl) async {
    if (avatarUrl.isEmpty) return;
    final current = userInfo.value;
    if (current == null) {
      showError('资料未加载，请稍后重试');
      return;
    }

    // 乐观更新：立即把新头像反映进 userInfo，头部/我的页/资料页（都绑定 userInfo）即时刷新，
    // 不等网络往返。User 全字段都在 toJson 里，fromJson 无损重建。
    userInfo.value = User.fromJson({...current.toJson(), 'avatar': avatarUrl});

    final payload = Map<String, dynamic>.from(current.toJson())
      ..['userId'] = int.tryParse(current.userId) ?? current.userId
      ..['avatar'] = avatarUrl;

    final response = await apiService.updateUserInfo(payload);
    handleApiResponse(response, onSuccess: (_) async {
      await getUserInfo(); // 以服务端为准确认，并刷新本地缓存
      pendingAvatar.value = null; // 网络头像已是新图，撤下本地预览（同一张图，无闪烁）
      showSuccess('头像已更新');
    }, onError: (_, __) {
      userInfo.value = current; // 更新失败回滚，避免展示未真正保存的头像
      pendingAvatar.value = null; // 撤下本地预览
    });
  }

  Future<void> getUserInfo() async {
    final response = await apiService.getUserInfo({'userId': userId.value});
    handleApiResponse(response, onSuccess: (data) {
      userInfo.value = data;
      // 按用户缓存资料，供下次冷启动 cached-first 水合（写失败不影响主流程）
      UserScopedStorage.write(_keyUserProfile, data.toJson());
    }, silent: true);
  }

  /// 冷启动 / 会话恢复：用**已知 userId**（避免 onInit 期间 Get.find 自身触发 GetX 重入）
  /// 从缓存水合用户资料，让头部/我的页立刻显示上次的昵称与头像；随后 getUserInfo 网络刷新覆盖。
  void _hydrateCachedProfile(String uid) {
    if (uid.isEmpty || userInfo.value != null) return;
    final cached = UserScopedStorage.readForUser<dynamic>(uid, _keyUserProfile);
    if (cached is Map) {
      try {
        userInfo.value = User.fromJson(Map<String, dynamic>.from(cached));
      } catch (_) {
        // 缓存脏数据：忽略，退回网络加载（不比原来更差）
      }
    }
  }

  /// 扫码授权：把二维码状态从 PENDING 推进到 AUTHORIZED。
  ///
  /// 后端返回的是**大写**状态串（IMConstant.QRCODE_*），授权成功即 `AUTHORIZED`。
  Future<bool> scanQrCode(String qrCodeContent) async {
    final response = await apiService.scanQRCode({
      'qrCode': qrCodeContent,
      'userId': int.tryParse(userId.value) ?? userId.value,
    });

    bool success = false;
    handleApiResponse(response, onSuccess: (data) {
      success = data.statusEnum == QRCodeStatus.authorized;
      if (!success) {
        Get.log('⚠️ 二维码授权未通过: status=${data.status}');
      }
    });
    return success;
  }

  /// 上传头像，返回可访问地址（失败返回空串）
  Future<String> uploadImage(File file) async {
    try {
      final uploaded = await Get.find<UploadService>()
          .upload(file, scene: UploadScene.avatar);
      return uploaded.path;
    } catch (e) {
      Get.log('❌ 上传头像失败: $e');
      return '';
    }
  }

  // ====================== 数据持久化 ======================

  Future<void> _loadStoredData() async {
    final storedToken = await _secureStorage.read(key: _keyToken);
    final storedRefresh = await _secureStorage.read(key: _keyRefreshToken);
    final storedUserId = _storage.read(_keyUserId);
    if (storedToken != null) token.value = storedToken;
    if (storedRefresh != null) refreshToken.value = storedRefresh;
    if (storedUserId != null) userId.value = storedUserId.toString();
    _restoreWebSocketRouting();
    // userId 落定后回填客户端配置：**传入 userId**，避免在 onInit 期间 Get.find 自身触发 GetX 重入
    ClientConfigStore.hydrate(userId.value);
    // cached-first：立刻用缓存资料水合头部/我的页，避免 getUserInfo 返回前闪「未登录」
    _hydrateCachedProfile(userId.value);
  }

  void _restoreWebSocketRouting() {
    final raw = _storage.read(_keyWsEndpoints);
    if (raw is! List) return;
    final endpoints =
        raw.map((value) => value.toString()).toList(growable: false);
    if (endpoints.isEmpty) return;
    try {
      _wsService.configureEndpoints(endpoints);
    } catch (e) {
      Get.log('⚠️ 已存储的 WebSocket 路由无效，使用运维兜底: $e');
      _wsService.resetEndpoints();
    }
  }

  void _setupListeners() {
    ever(token, (val) async {
      if (val.isEmpty) {
        await _secureStorage.delete(key: _keyToken);
      } else {
        await _secureStorage.write(key: _keyToken, value: val);
      }
    });
    ever(refreshToken, (val) async {
      if (val.isEmpty) {
        await _secureStorage.delete(key: _keyRefreshToken);
      } else {
        await _secureStorage.write(key: _keyRefreshToken, value: val);
      }
    });
    ever(userId, (val) {
      if (val.isEmpty) {
        _storage.remove(_keyUserId);
      } else {
        _storage.write(_keyUserId, val);
      }
    });
  }

  Map<String, dynamic>? _safeDecodeJson(dynamic raw) {
    try {
      if (raw is String) return jsonDecode(raw) as Map<String, dynamic>;
      if (raw is Map<String, dynamic>) return raw;
      if (raw is Map) return Map<String, dynamic>.from(raw);
      if (raw is IMConnectMessage) {
        return raw.toJson();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> _processToLogin() async {
    showInfo('登录已失效，请重新登录');
    await logout(navigateToLogin: true);
  }

  /// 用 refreshToken 换取新的访问令牌，返回是否成功。
  ///
  /// 两条链路共用：
  /// - HTTP 401（[ApiService] 的 `onUnauthorized`）——刷新成功后 Http 会自动重放原请求；
  /// - WS 下推 103 REFRESH_TOKEN（[_processRefreshToken]）。
  ///
  /// 这里**不做**跳登录页：失败与否交给调用方处理（Http 侧走 `onAuthExpired`）。
  /// 并发保护：Http 层已做单飞，这里再用 [_refreshInFlight] 兜住 WS 与 HTTP 同时触发的情况。
  Future<bool> refreshAccessToken() async {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final task = _doRefreshAccessToken();
    _refreshInFlight = task;
    try {
      return await task;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<bool> _doRefreshAccessToken() async {
    if (refreshToken.value.isEmpty) {
      final stored = await _secureStorage.read(key: _keyRefreshToken);
      if (stored != null && stored.isNotEmpty) {
        refreshToken.value = stored;
      }
    }
    if (refreshToken.value.isEmpty) {
      Get.log('❌ 无 refreshToken，无法刷新');
      return false;
    }

    final res = await apiService.refreshToken(refreshToken.value);
    if (!res.isSuccess || res.data == null) {
      Get.log('❌ Token 刷新失败: [${res.code}] ${res.message}');
      return false;
    }

    final data = res.data!;
    if (data.accessToken.isEmpty) {
      Get.log('❌ Token 刷新返回空 accessToken');
      return false;
    }

    token.value = data.accessToken;
    if (data.refreshToken != null && data.refreshToken!.isNotEmpty) {
      refreshToken.value = data.refreshToken!;
    }
    // 令牌换了，长连接也要用新令牌重新注册，否则下一次心跳/上行会被服务端判为失效
    _wsService.register(token.value);
    Get.log('✅ Token 已刷新');
    return true;
  }

  /// WS 下推 103：服务端提示令牌即将/已经过期
  Future<void> _processRefreshToken() async {
    final ok = await refreshAccessToken();
    if (!ok) {
      await _processToLogin();
    }
  }
}
