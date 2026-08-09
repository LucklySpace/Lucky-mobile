import 'dart:async';

/// WebSocket 上行请求 / 响应关联器（对齐 lucky-client 的 useWsRequest）。
///
/// 聊天消息经 WS 上行后是「发后即忘」，服务端异步回送 ACK_RESP(301)（携带原 requestId）
/// 表示已受理，或业务失败时回送 SEND_FAILED(304)。本单例把 requestId 关联到一个 Completer：
/// - [resolve]：收到 ACK_RESP → 兑现；
/// - [reject]：收到失败信令 → 拒绝；
/// - 超时未收到任何回执 → 以 [TimeoutException] 拒绝并清理。
///
/// 这样发送方可以像原来 await HTTP 那样 await 上行结果、在失败/超时得到反馈，
/// 避免重连窗口内的静默丢失。
class WsRequestResult {
  const WsRequestResult(this.requestId, {this.data, this.message});

  final String requestId;
  final Object? data;
  final String? message;
}

class _Pending {
  _Pending(this.completer, this.timer);

  final Completer<WsRequestResult> completer;
  final Timer timer;
}

class WsRequestRegistry {
  WsRequestRegistry._();

  static final WsRequestRegistry instance = WsRequestRegistry._();

  static const Duration defaultTimeout = Duration(seconds: 15);

  final Map<String, _Pending> _pending = {};

  int get pendingSize => _pending.length;

  /// 登记一个待确认的上行请求；超时后以 [TimeoutException] 拒绝并清理。
  ///
  /// [requestId] 必须由客户端生成并随消息一起上行（复用 messageTempId）。
  Future<WsRequestResult> track(String requestId, {Duration? timeout}) {
    if (requestId.isEmpty) {
      return Future.error(ArgumentError('track 需要非空 requestId'));
    }
    // 同一 requestId 若已在途，先覆盖清理旧的，避免悬挂
    _cleanup(requestId, StateError('requestId 被新的请求覆盖'));

    final completer = Completer<WsRequestResult>();
    final timer = Timer(timeout ?? defaultTimeout, () {
      _pending.remove(requestId);
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('WS 请求超时未收到回执: requestId=$requestId'),
        );
      }
    });
    _pending[requestId] = _Pending(completer, timer);
    return completer.future;
  }

  /// 收到 ACK_RESP 时调用。
  void resolve(String requestId, {Object? data, String? message}) {
    final p = _pending.remove(requestId);
    if (p == null) return;
    p.timer.cancel();
    if (!p.completer.isCompleted) {
      p.completer
          .complete(WsRequestResult(requestId, data: data, message: message));
    }
  }

  /// 收到失败信令时调用。
  void reject(String requestId, {String? message}) {
    final p = _pending.remove(requestId);
    if (p == null) return;
    p.timer.cancel();
    if (!p.completer.isCompleted) {
      p.completer
          .completeError(Exception(message ?? 'WS 请求失败: requestId=$requestId'));
    }
  }

  /// 静默清理（无 pending 时不做任何事）。
  void _cleanup(String requestId, Object reason) {
    final p = _pending.remove(requestId);
    if (p == null) return;
    p.timer.cancel();
    if (!p.completer.isCompleted) p.completer.completeError(reason);
  }
}
