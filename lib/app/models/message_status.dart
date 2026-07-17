/// 本端发出的消息的发送状态（会落库）。
///
/// 只有三态，刻意不做得更细：客户端能观测到的行为差异就是「在途 / 成功 / 失败」。
/// 再细分（创建中、排队中、等待确认、优先级…）在没有本地发送队列的前提下不会带来任何
/// 行为区别，只会让状态机白白变复杂——此前那版 6 态枚举 + 优先级 + 重试配置一处都没被用上，
/// 就是这个原因。等真的要做离线发送队列时再按需要扩。
///
/// **服务端下发的消息一律是 [sent]**；只有自己发的消息才会经历 sending → sent / failed。
enum MessageSendStatus {
  /// 发送中：已乐观上屏，HTTP 请求在途
  sending(sendingCode),

  /// 已发送：服务端已受理并返回了正式 messageId
  sent(sentCode),

  /// 发送失败：**服务端明确拒绝**（禁言、参数不合法、被拉黑…），需用户手动重发。
  ///
  /// 与 [queued] 的区别很关键：这类失败**不能自动重试**——服务端已经给出了确定的否定答复，
  /// 再发一百遍还是同样的结果，只会白白刷屏。
  failed(failedCode),

  /// 排队中：**因网络不可用而没发出去**，网络恢复后自动重试。
  ///
  /// 断网时不该把消息标成「失败」让用户自己一条条点重发——那是把网络问题的成本转嫁给用户。
  queued(queuedCode);

  const MessageSendStatus(this.code);

  /// 落库用的整型编码
  final int code;

  // Dart 的默认参数值必须是编译期常量，写不了 `MessageSendStatus.sent.code`，
  // 所以把编码也暴露成 const。
  static const int sendingCode = 0;
  static const int sentCode = 1;
  static const int failedCode = 2;
  static const int queuedCode = 3;

  static MessageSendStatus fromCode(int? code) {
    return switch (code) {
      sendingCode => MessageSendStatus.sending,
      failedCode => MessageSendStatus.failed,
      queuedCode => MessageSendStatus.queued,
      _ => MessageSendStatus.sent,
    };
  }

  bool get isSending => this == MessageSendStatus.sending;

  bool get isFailed => this == MessageSendStatus.failed;

  bool get isSent => this == MessageSendStatus.sent;

  bool get isQueued => this == MessageSendStatus.queued;

  /// 是否处于「还没发出去」的状态（需要在气泡上给出提示）
  bool get isPending => !isSent;
}
