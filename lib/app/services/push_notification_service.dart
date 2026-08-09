import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:uuid/uuid.dart';

import '../api/api_service.dart';
import '../controller/user_controller.dart';
import 'notification_service.dart';

/// FCM 后台消息处理器（顶层函数，必须 `@pragma('vm:entry-point')`）。
///
/// App 被杀 / 后台收到 **data** 消息时在独立 isolate 触发；**notification** 类型消息由系统直接
/// 展示到通知栏，无需在此处理。这里保持最小逻辑：确保 Firebase 初始化即可，正文仍由 App 下次
/// 前台经离线补投 / 拉历史补齐。
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // 原生配置缺失时静默降级
  }
}

/// 离线系统推送服务（FCM / iOS 经 Firebase 桥接 APNs）。
///
/// 职责：
/// - 初始化 Firebase 与权限申请（原生配置缺失时 [onInit] try/catch 降级为 no-op，不影响 App 启动）；
/// - 获取 / 刷新推送 token 并上报后端（[ApiService.registerPushToken]）；
/// - 前台消息转本地通知（复用 [LocalNotificationService]）；
/// - 通知点击跳转到对应会话。
///
/// 端到端设计见 `lucky-cloud/docs/push-notification.md`。启用前置：
///   1. `flutter pub get`（拉取 firebase_core / firebase_messaging）；
///   2. 放置 `google-services.json`（Android）/ `GoogleService-Info.plist`（iOS）等原生配置；
///   3. iOS 在 Apple Developer 配 APNs Auth Key 并接入 Firebase。
class PushNotificationService extends GetxService {
  static PushNotificationService get to => Get.find();

  static const String _deviceIdKey = 'push_device_id';
  // 本 Flutter 侧统一走 FCM token（iOS 由 Firebase 桥接 APNs），对应后端 PushChannel.FCM。
  // 若后续要走原生 APNs / VoIP 直连，可扩展为按平台上报 APNS / VOIP 通道。
  static const String _channel = 'FCM';

  final _storage = GetStorage();
  FirebaseMessaging? _messaging;
  bool _available = false;

  bool get isAvailable => _available;

  @override
  Future<void> onInit() async {
    super.onInit();
    try {
      await Firebase.initializeApp();
      _messaging = FirebaseMessaging.instance;
      _available = true;
    } catch (e) {
      // 原生 Firebase 配置未就绪：降级为 no-op，不阻断 App 启动
      Get.log('⚠️ 推送不可用（Firebase 未配置），降级为本地通知: $e');
      return;
    }

    await _setup();
  }

  Future<void> _setup() async {
    final messaging = _messaging!;
    try {
      // 1. 申请通知权限（iOS/Android 13+）
      await messaging.requestPermission(alert: true, badge: true, sound: true);

      // 2. 后台/终止态消息处理器
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // 3. 前台消息 → 本地通知（前台系统默认不弹，需手动展示）
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);

      // 4. 点击通知唤起 App（后台态）
      FirebaseMessaging.onMessageOpenedApp.listen(_onNotificationOpened);

      // 5. 冷启动（终止态点击通知拉起）
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _onNotificationOpened(initialMessage);
      }

      // 6. token 刷新自动重新上报
      messaging.onTokenRefresh.listen(_syncToken);

      // 7. 已登录则立即上报当前 token
      await syncTokenIfLoggedIn();
    } catch (e) {
      Get.log('❌ 推送初始化失败: $e');
    }
  }

  /// 登录成功后调用：拿到 token 并上报后端。未登录 / 不可用时静默跳过。
  Future<void> syncTokenIfLoggedIn() async {
    if (!_available) return;
    if (!_isLoggedIn) return;
    try {
      final token = await _messaging!.getToken();
      if (token != null && token.isNotEmpty) {
        await _syncToken(token);
      }
    } catch (e) {
      Get.log('❌ 获取推送 token 失败: $e');
    }
  }

  Future<void> _syncToken(String token) async {
    if (!_isLoggedIn) return;
    try {
      final result = await ApiService.to.registerPushToken({
        'deviceId': _deviceId,
        'platform': Platform.isIOS ? 'IOS' : 'ANDROID',
        'channel': _channel,
        'token': token,
        'notificationEnabled': true,
        'timezone': DateTime.now().timeZoneName,
      });
      if (result.isSuccess) {
        Get.log('📲 推送 token 已上报');
      } else {
        Get.log('❌ 上报推送 token 失败: ${result.message}');
      }
    } catch (e) {
      Get.log('❌ 上报推送 token 失败: $e');
    }
  }

  /// 登出时调用：注销该设备的推送 token，避免继续向旧账号推送。
  Future<void> unregister() async {
    try {
      final result = await ApiService.to.unregisterPushToken({
        'deviceId': _deviceId,
        'channel': _channel,
      });
      if (!result.isSuccess) {
        Get.log('❌ 注销推送 token 失败: ${result.message}');
      }
    } catch (e) {
      Get.log('❌ 注销推送 token 失败: $e');
    }
  }

  // ==================== 消息处理 ====================

  void _onForegroundMessage(RemoteMessage message) {
    try {
      final data = message.data;
      final sessionId = data['sessionId'] ?? '';
      final notif = message.notification;
      final title = notif?.title ?? data['senderId'] ?? 'Lucky IM';
      final body = notif?.body ?? '你收到一条新消息';
      if (sessionId.isEmpty) return;
      // 复用本地通知（点击 payload=sessionId → LocalNotificationService 内的会话跳转）
      Get.find<LocalNotificationService>().showMessageNotification(
        chatId: sessionId,
        senderName: title,
        content: body,
      );
    } catch (e) {
      Get.log('❌ 处理前台推送失败: $e');
    }
  }

  void _onNotificationOpened(RemoteMessage message) {
    try {
      final sessionId = message.data['sessionId'] ?? '';
      if (sessionId.isEmpty) return;
      Get.find<LocalNotificationService>().routeToChat(sessionId);
    } catch (e) {
      Get.log('❌ 处理推送点击失败: $e');
    }
  }

  // ==================== 工具 ====================

  bool get _isLoggedIn {
    final uid = Get.find<UserController>().userId.value;
    return uid.isNotEmpty;
  }

  /// 稳定的本机设备标识（卸载重装会变），持久化在本地。
  String get _deviceId {
    var id = _storage.read<String>(_deviceIdKey);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      _storage.write(_deviceIdKey, id);
    }
    return id;
  }
}
