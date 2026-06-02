/// 认证会话相关事件名（通过 [EventBus] 广播）。
abstract final class AuthEvents {
  /// 登录成功或冷启动恢复会话后触发，`data` 为 [AuthSessionPayload]。
  static const String sessionReady = 'auth/session_ready';

  /// 登出或会话失效清理后触发。
  static const String sessionCleared = 'auth/session_cleared';
}

/// 登录/恢复会话事件载荷。
class AuthSessionPayload {
  const AuthSessionPayload({
    required this.userId,
    this.token = '',
  });

  final String userId;
  final String token;

  bool get isValid => userId.isNotEmpty;
}
