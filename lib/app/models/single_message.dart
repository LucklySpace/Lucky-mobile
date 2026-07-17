import 'package:floor/floor.dart';

import 'message_status.dart';

/// single_message
///
/// 索引 `(peerId, sequence)` 服务会话内分页（`getMessagesByPage`）：会话身份由 [peerId] 单列
/// 表达，`ORDER BY sequence DESC` 可由索引直接出序，零排序。
/// 若退回双向 `OR` 条件，SQLite 会走 MULTI-INDEX OR，两路有序流它不做归并，排序必然退回临时 B 树。
@Entity(tableName: 'single_message', indices: [
  Index(value: ['peerId', 'sequence'])
])
class SingleMessage {
  /// 消息 ID（主键）
  @primaryKey
  String messageId;

  /// 发送者用户 ID
  String fromId;

  /// 接收者用户 ID
  String toId;

  /// **会话身份**：从 [ownerId] 视角看的对端 id（自己发的取 toId，对方发的取 fromId）。
  ///
  /// 单聊消息天然双向（a→b 与 b→a 同属一个会话），此前只能用
  /// `(fromId=我 AND toId=对方) OR (fromId=对方 AND toId=我)` 定位会话——这个 OR 让 SQLite
  /// 走 MULTI-INDEX OR，两路索引扫描结果**不做有序归并**，`ORDER BY sequence` 必然退回临时 B 树。
  /// 用恒定单列表达会话后，`WHERE peerId=? ORDER BY sequence DESC` 由索引直接出序。
  ///
  /// 由 [IMessage.toSingleMessage] 统一派生，不要在别处各自算。
  String peerId;

  /// 消息所有者 ID（一般与 fromId 相同）
  String ownerId;

  /// 消息正文内容
  String messageBody;

  /// 消息内容类型（如 text/image/video）
  int messageContentType;

  /// 消息发送时间戳（毫秒）
  int messageTime;

  /// 应用层消息类型（如 chat/notification_service.dart）
  int messageType;

  /// 阅读状态：0 未读，1 已读
  int readStatus;

  /// 消息序列号，用于排序、去重
  int sequence;

  /// 扩展字段，存放额外 JSON 信息
  String? extra;

  /// 发送状态：见 [MessageSendStatus]（0 发送中 / 1 已发送 / 2 发送失败）。
  ///
  /// 服务端下发的消息一律是「已发送」；只有本端发出的消息才会经历「发送中 → 已发送/失败」。
  /// 失败的消息**必须留在库里**，否则用户重启 App 后连"哪条没发出去"都看不到，更别提重发。
  int sendStatus;

  /// 客户端生成的临时 ID。
  ///
  /// 乐观发送时服务端还没给 messageId，本地先用 tempId 占位当主键；
  /// 服务端回包后换成真实 messageId。重发时靠它定位并清掉旧的那条占位记录。
  String? messageTempId;

  SingleMessage({
    required this.messageId,
    required this.fromId,
    required this.toId,
    required this.peerId,
    required this.ownerId,
    required this.messageBody,
    required this.messageContentType,
    required this.messageTime,
    required this.messageType, // MessageType.SINGLE_MESSAGE.code
    required this.readStatus,
    required this.sequence,
    this.extra,
    this.sendStatus = MessageSendStatus.sentCode,
    this.messageTempId,
  });

  /// 派生 [peerId]：自己发的取 toId，对方发的取 fromId。
  ///
  /// 单聊会话身份的**唯一定义处**——两个方向必须收敛到同一个值，否则按 peerId 查会漏掉一半消息。
  /// 与 lucky-client 的 `single_peer_id`（Rust）同口径。
  static String derivePeerId({
    required String ownerId,
    required String fromId,
    required String toId,
  }) =>
      fromId == ownerId ? toId : fromId;

  Map<String, dynamic> toJson() {
    return {
      'messageId': messageId,
      'fromId': fromId,
      'toId': toId,
      'peerId': peerId,
      'ownerId': ownerId,
      'messageBody': messageBody,
      'messageContentType': messageContentType,
      'messageTime': messageTime,
      'messageType': messageType,
      'readStatus': readStatus,
      'sequence': sequence,
      'extra': extra,
      'sendStatus': sendStatus,
      'messageTempId': messageTempId,
    };
  }

  factory SingleMessage.fromJson(Map<String, dynamic> json) {
    return SingleMessage(
      messageId: json['messageId'] as String,
      fromId: json['fromId'] as String,
      toId: json['toId'] as String,
      // peerId 是本地派生列（服务端不下发），缺失时按 owner 视角补齐
      peerId: json['peerId'] as String? ??
          derivePeerId(
            ownerId: json['ownerId'] as String,
            fromId: json['fromId'] as String,
            toId: json['toId'] as String,
          ),
      ownerId: json['ownerId'] as String,
      messageBody: json['messageBody'] as String,
      messageContentType: json['messageContentType'] as int,
      messageTime: json['messageTime'] as int,
      messageType: json['messageType'] as int? ?? 1,
      // MessageType.SINGLE_MESSAGE.code
      readStatus: json['readStatus'] as int,
      sequence: json['sequence'] as int,
      extra: json['extra'] as String?,
      sendStatus:
          json['sendStatus'] as int? ?? MessageSendStatus.sentCode,
      messageTempId: json['messageTempId'] as String?,
    );
  }
}
