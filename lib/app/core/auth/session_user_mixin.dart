import 'package:get/get.dart';

import '../../controller/user_controller.dart';
import '../../services/event_bus_service.dart';
import 'auth_events.dart';

/// 订阅认证事件后可取消。
class AuthEventSubscription {
  AuthEventSubscription(this._dispose);

  final void Function() _dispose;
  bool _cancelled = false;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _dispose();
  }
}

/// 为业务 Controller 提供统一的当前用户 ID（单一数据源：[UserController]）。
mixin SessionUserMixin on GetxController {
  UserController get userSession => UserController.to;

  /// 与 [UserController.userId] 同一响应式引用，登录后自动有值。
  RxString get userId => userSession.userId;

  String get currentUserId => userId.value;

  bool get isLoggedIn => currentUserId.isNotEmpty;

  EventBus get _authEventBus => Get.find<EventBus>();

  /// 未登录时提示并返回 false。
  bool ensureLoggedIn({bool showMessage = true}) {
    if (isLoggedIn) return true;
    if (showMessage) {
      Get.snackbar(
        '提示',
        '请先登录',
        snackPosition: SnackPosition.TOP,
        duration: const Duration(seconds: 2),
      );
    }
    return false;
  }

  /// 监听登录成功 / 登出广播；若启动时已登录会立即触发 [onSessionReady]。
  AuthEventSubscription bindAuthEvents({
    void Function(AuthSessionPayload payload)? onSessionReady,
    void Function()? onSessionCleared,
  }) {
    void handleReady(dynamic data) {
      final payload = data is AuthSessionPayload
          ? data
          : AuthSessionPayload(userId: currentUserId);
      if (!payload.isValid) return;
      onSessionReady?.call(payload);
    }

    void handleCleared(dynamic _) => onSessionCleared?.call();

    _authEventBus.on(AuthEvents.sessionReady, handleReady);
    _authEventBus.on(AuthEvents.sessionCleared, handleCleared);

    if (isLoggedIn && onSessionReady != null) {
      onSessionReady(AuthSessionPayload(userId: currentUserId));
    }

    return AuthEventSubscription(() {
      _authEventBus.off(AuthEvents.sessionReady, handleReady);
      _authEventBus.off(AuthEvents.sessionCleared, handleCleared);
    });
  }
}
