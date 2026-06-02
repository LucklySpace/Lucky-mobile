import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart' as dio;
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
import '../core/base/base_controller.dart';
import '../core/handlers/error_handler.dart';
import '../models/message_receive.dart';
import '../models/user.dart';
import '../core/auth/auth_events.dart';
import '../services/event_bus_service.dart';
import '../services/websocket_service.dart';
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
  bool _refreshingToken = false;
  StreamSubscription? _statusSubscription; // WebSocket 状态订阅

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
        case MessageType.heartBeatSuccess:
        case MessageType.ackResp:
          break;
        case MessageType.registerFailed:
          Get.log('❌ WebSocket 注册失败: ${message['message']}');
          break;
        case MessageType.duplicateLogin:
          showInfo('账号已在其他设备登录');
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
        case MessageType.forceLogout:
        case MessageType.logout:
        case MessageType.loginExpired:
          _processToLogin();
          break;
        case MessageType.refreshToken:
          _processRefreshToken();
          break;
        default:
          break;
      }
    } catch (e) {
      showError('处理 WebSocket 消息出错: $e');
    }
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

  Future<void> sendVerificationCode(String phone) async {
    final response =
        await apiService.sendSms({'phone': phone, 'type': 'login'});
    handleApiResponse(response, onSuccess: (data) {
      Get.log('✅ 验证码已发送');
    });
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

  Future<void> getUserInfo() async {
    final response = await apiService.getUserInfo({'userId': userId.value});
    handleApiResponse(response, onSuccess: (data) {
      userInfo.value = data;
    }, silent: true);
  }

  Future<bool> scanQrCode(String qrCodeContent) async {
    final response = await apiService.scanQRCode({
      'qrCode': qrCodeContent,
      'userId': userId.value,
    });

    bool success = false;
    handleApiResponse(response, onSuccess: (data) {
      success = data.status == 2;
    });
    return success;
  }

  Future<String> uploadImage(File file) async {
    try {
      final identifier = file.path.hashCode.abs().toString();
      final formData = dio.FormData.fromMap({
        'file': await dio.MultipartFile.fromFile(
          file.path,
          filename: file.path.split('/').last,
        ),
      });
      final res = await apiService.uploadAvatar(identifier, formData);
      if (res.isSuccess && res.data != null) {
        final url = res.data!['url'] ?? res.data!['path'] ?? res.data!['avatar'];
        return url?.toString() ?? '';
      }
    } catch (e) {
      Get.log('❌ 上传头像失败: $e');
    }
    return '';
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

  Future<void> _processRefreshToken() async {
    if (_refreshingToken) return;
    _refreshingToken = true;
    try {
      if (refreshToken.value.isEmpty) {
        final stored = await _secureStorage.read(key: _keyRefreshToken);
        if (stored != null && stored.isNotEmpty) {
          refreshToken.value = stored;
        }
      }
      if (refreshToken.value.isEmpty) {
        await _processToLogin();
        return;
      }

      final res = await apiService.refreshToken(refreshToken.value);
      handleApiResponse(res, onSuccess: (data) {
        if (data.accessToken.isNotEmpty) {
          token.value = data.accessToken;
        }
        if (data.refreshToken != null && data.refreshToken!.isNotEmpty) {
          refreshToken.value = data.refreshToken!;
        }
        if (token.value.isNotEmpty) {
          _wsService.register(token.value);
        }
        Get.log('✅ Token 已刷新');
      }, onError: (code, message) async {
        Get.log('❌ Token 刷新失败: [$code] $message');
        await _processToLogin();
      }, silent: true);
    } finally {
      _refreshingToken = false;
    }
  }
}
