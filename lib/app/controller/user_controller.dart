import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_im/exceptions/app_exception.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../../constants/app_message.dart';
import '../../proto/im_connect.pb.dart';
import '../../proto/im_connect_json.dart';
import '../../routes/app_routes.dart';
import '../../utils/rsa.dart';
import '../../utils/slider_captcha.dart';
import '../core/base/base_controller.dart';
import '../core/handlers/error_handler.dart';
import '../models/auth.dart';
import '../models/message_receive.dart';
import '../models/user.dart';
import '../core/auth/auth_events.dart';
import '../services/business_notification.dart';
import '../services/event_bus_service.dart';
import '../services/push_notification_service.dart';
import '../services/upload_service.dart';
import '../services/websocket_service.dart';
import '../services/ws_request_registry.dart';
import 'chat_controller.dart';
import 'contact_controller.dart';

/// 用户控制器：管理用户认证、存储、WebSocket 连接
class UserController extends BaseController with WidgetsBindingObserver {
  // 单例访问
  static UserController get to => Get.find();

  // ---------- 常量定义（配置/固定值） ----------
  static const _keyUserId = 'userId';
  static const _keyToken = 'token';
  static const _keyRefreshToken = 'refreshToken';

  // ---------- 依赖注入（外部服务/控制器） ----------
  final _storage = GetStorage();
  final _secureStorage = const FlutterSecureStorage();
  final _wsService = Get.find<WebSocketService>();
  final _eventBus = Get.find<EventBus>();
  ChatController get _chatController => Get.find<ChatController>();

  ContactController get _contactController => Get.find<ContactController>();

  // ---------- 响应式状态（用于界面/其他模块监听） ----------
  final RxString userId = ''.obs; // 用户 ID
  final RxString token = ''.obs; // 认证令牌
  final RxString refreshToken = ''.obs; // 刷新令牌
  final Rxn<User> userInfo = Rxn<User>(); // 用户详细信息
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
      _tryRestoreSession();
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

      final response = await apiService.login({
        'principal': username,
        'credentials': encryptedPassword,
        'authType': authType,
      });

      bool success = false;
      handleApiResponse(response, onSuccess: (data) {
        token.value = data.accessToken;
        userId.value = data.userId;
        if (data.refreshToken != null && data.refreshToken!.isNotEmpty) {
          refreshToken.value = data.refreshToken!;
        }
        Get.log('✅ 登录成功，用户ID: ${data.userId}');
        startConnect();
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
      token.value = '';
      refreshToken.value = '';
      userId.value = '';
      userInfo.value = null;
      _pendingToken = null;
      _pendingRefreshToken = null;
      _pendingUserId = null;

      _wsService.closeSocket();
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
    } catch (e) {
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
    final requestId =
        (data is Map ? data['requestId']?.toString() : null) ??
            message['requestId']?.toString();

    // 拒绝对应的发送等待（占位置 failed）；首条即可，后续重复的会因无 pending 而 no-op
    if (requestId != null && requestId.isNotEmpty) {
      WsRequestRegistry.instance.reject(requestId, message: reason);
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
      case BusinessNotificationTarget.groups:
        _contactController.fetchGroups();
        final groupId = route.groupId;
        if (route.refreshGroupMembers && groupId != null) {
          _chatController.getGroupMembers(groupId, forceRefresh: true);
        }
        break;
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
    final parsedMessage = MessageVideoCallDto.fromJson(data);
    _chatController.handleCallMessage(parsedMessage);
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

    final payload = Map<String, dynamic>.from(current.toJson())
      ..['userId'] = int.tryParse(current.userId) ?? current.userId
      ..['avatar'] = avatarUrl;

    final response = await apiService.updateUserInfo(payload);
    handleApiResponse(response, onSuccess: (_) async {
      await getUserInfo();
      showSuccess('头像已更新');
    });
  }

  Future<void> getUserInfo() async {
    final response = await apiService.getUserInfo({'userId': userId.value});
    handleApiResponse(response, onSuccess: (data) {
      userInfo.value = data;
    }, silent: true);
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
