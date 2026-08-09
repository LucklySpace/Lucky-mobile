import 'dart:convert';

import '../../constants/app_message.dart'
    show MessageType, MessageContentType, IMessageReadStatus;
import '../../utils/api_response.dart';
import 'group_message.dart';
import 'message_status.dart';
import 'single_message.dart';

/// 新版 Message DTO，参考后端 IMessage 定义并扩展
class MessageVideoCallDto {
  final String fromId; // 发送者ID
  final String toId; // 接收者ID
  final int? type; // 消息类型

  MessageVideoCallDto({required this.fromId, required this.toId, this.type});

  factory MessageVideoCallDto.fromJson(Map<String, dynamic> json) {
    return MessageVideoCallDto(
      fromId: json['fromId']?.toString() ?? '',
      toId: json['toId']?.toString() ?? '',
      type: _parseIntSafely(json['type']),
    );
  }

  static int _parseIntSafely(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

/// 消息接收数据传输对象
/// 对应后端 IMessage
class IMessage {
  /// 发送者ID
  final String fromId;

  /// 消息临时ID（客户端生成）
  final String? messageTempId;

  /// 消息唯一标识（服务端生成，可为空）
  final String messageId;

  /// 消息内容类型（用于决定 messageBody 的具体类型）
  final int messageContentType;

  /// 消息体，根据 messageContentType 解析
  final MessageBody? messageBody;

  /// 消息时间戳（毫秒）
  final int messageTime;

  /// 消息读取状态
  final int readStatus;

  /// 消息序号（用于排序）
  final int sequence;

  /// 额外信息（Map）
  final Map<String, dynamic>? extra;

  /// 引用的消息信息（reply）
  final ReplyMessageInfo? replyMessage;

  /// 被 @ 的用户 ID 列表
  final List<String>? mentionedUserIds;

  /// 是否 @ 所有人
  final bool? mentionAll;

  /// 单聊接收者ID（仅在单聊时使用）
  final String? toId;

  /// 群组ID（仅在群聊时使用）
  final String? groupId;

  /// 消息类型（单聊/群聊/系统等）
  final int messageType;

  /// 发送状态。服务端下发的消息一律是 [MessageSendStatus.sent]；
  /// 只有本端发出的消息才会经历 sending → sent / failed。
  final MessageSendStatus sendStatus;

  const IMessage({
    required this.fromId,
    this.messageTempId,
    required this.messageId,
    required this.messageContentType,
    this.messageBody,
    required this.messageTime,
    required this.readStatus,
    required this.sequence,
    this.replyMessage,
    this.mentionedUserIds,
    this.mentionAll,
    this.toId,
    this.groupId,
    required this.messageType,
    this.extra,
    this.sendStatus = MessageSendStatus.sent,
  });

  /// 复制并改写部分字段（主要用于推进发送状态）
  IMessage copyWith({
    String? messageId,
    MessageSendStatus? sendStatus,
    int? sequence,
    MessageBody? messageBody,
    int? messageContentType,
    Map<String, dynamic>? extra,
  }) {
    return IMessage(
      fromId: fromId,
      messageTempId: messageTempId,
      messageId: messageId ?? this.messageId,
      messageContentType: messageContentType ?? this.messageContentType,
      messageBody: messageBody ?? this.messageBody,
      messageTime: messageTime,
      readStatus: readStatus,
      sequence: sequence ?? this.sequence,
      replyMessage: replyMessage,
      mentionedUserIds: mentionedUserIds,
      mentionAll: mentionAll,
      toId: toId,
      groupId: groupId,
      messageType: messageType,
      extra: extra ?? this.extra,
      sendStatus: sendStatus ?? this.sendStatus,
    );
  }

  /// 图片消息的 Hero 转场 tag。
  ///
  /// 必须全局唯一：直接用 URL 当 tag 的话，同一张图被发送多次就会出现多个同 tag 的 Hero，
  /// 它们同时可见时 Flutter 会抛「multiple heroes share the same tag」。
  /// 气泡与图片预览页**必须调用同一个方法**取值，否则 tag 对不上、转场动画直接失效。
  String get imageHeroTag => 'image-$messageId-$sequence';

  /// 归一化 WS/HTTP 原始 payload（解包 message 外壳、protobuf Struct.value 等）
  static Map<String, dynamic> normalizePayload(dynamic raw) {
    if (raw == null) return {};

    Map<String, dynamic>? map;
    if (raw is Map<String, dynamic>) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          map = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        return {};
      }
    }

    if (map == null || map.isEmpty) return {};

    // HTTP: SingleMessageSendVo / GroupMessageSendVo → { message: {...} }
    final nestedMessage = map['message'];
    if (nestedMessage is Map) {
      return Map<String, dynamic>.from(nestedMessage);
    }

    // Protobuf Any → Struct → { value: {...} }
    final nestedValue = map['value'];
    if (nestedValue is Map) {
      final inner = Map<String, dynamic>.from(nestedValue);
      if (_looksLikeMessageMap(inner)) {
        return inner;
      }
    }

    return map;
  }

  static bool _looksLikeMessageMap(Map<String, dynamic> map) {
    return map.containsKey('fromId') ||
        map.containsKey('fromUserId') ||
        map.containsKey('messageId') ||
        map.containsKey('messageContentType') ||
        map.containsKey('messageBody');
  }

  static int _resolveChatMessageType(
    Map<String, dynamic> json, {
    int? envelopeMessageType,
  }) {
    final explicit = _parseIntSafely(json['messageType']);
    if (explicit == MessageType.singleMessage.code ||
        explicit == MessageType.groupMessage.code) {
      return explicit;
    }

    if (envelopeMessageType == MessageType.singleMessage.code ||
        envelopeMessageType == MessageType.groupMessage.code) {
      return envelopeMessageType!;
    }

    if (json.containsKey('groupId') &&
        json['groupId']?.toString().isNotEmpty == true) {
      return MessageType.groupMessage.code;
    }
    if (json.containsKey('toId') &&
        json['toId']?.toString().isNotEmpty == true) {
      return MessageType.singleMessage.code;
    }

    return explicit;
  }

  /// 统一入口：WS data / HTTP 响应 / 嵌套 payload 均可解析
  factory IMessage.fromPayload(
    dynamic raw, {
    int? envelopeMessageType,
  }) {
    final normalized = normalizePayload(raw);
    if (normalized.isEmpty) {
      throw FormatException('消息 payload 为空或格式无效: $raw');
    }

    final chatType = _resolveChatMessageType(
      normalized,
      envelopeMessageType: envelopeMessageType,
    );

    final json = Map<String, dynamic>.from(normalized);
    json['messageType'] = chatType;

    if (!json.containsKey('fromId') && json.containsKey('fromUserId')) {
      json['fromId'] = json['fromUserId'];
    }
    if (!json.containsKey('messageTempId') &&
        json.containsKey('clientMessageId')) {
      json['messageTempId'] = json['clientMessageId'];
    }

    return IMessage.fromJson(json);
  }

  /// 从 JSON 映射创建 MessageReceiveDto
  factory IMessage.fromJson(Map<String, dynamic> json) {
    final int contentType = _resolveMessageContentType(json);
    final int mType = _resolveChatMessageType(json);
    final bodyMap = _messageBodyMap(json['messageBody']);

    return IMessage(
      fromId: json['fromId']?.toString() ?? '',
      messageTempId: json['messageTempId']?.toString(),
      messageId: json['messageId']?.toString() ?? '',
      messageContentType: contentType,
      messageBody: _parseMessageBody(bodyMap, contentType),
      messageTime: ApiResponse.parseEpochMillis(json['messageTime']),
      readStatus: _parseIntSafely(json['readStatus'],
          defaultValue: IMessageReadStatus.UNREAD.code),
      sequence: _parseIntSafely(json['sequence']),
      extra: json['extra'] is Map
          ? Map<String, dynamic>.from(json['extra'])
          : (json['ext'] is Map
              ? Map<String, dynamic>.from(json['ext'])
              : (json['extra'] != null ? _tryDecode(json['extra']) : null)),
      replyMessage:
          _parseReplyMessage(json['replyMessage'] ?? bodyMap?['replyMessage']),
      mentionedUserIds:
          (json['mentionedUserIds'] ?? bodyMap?['mentionedUserIds']) != null
              ? List<String>.from(
                  json['mentionedUserIds'] ?? bodyMap!['mentionedUserIds'])
              : null,
      mentionAll:
          _parseNullableBool(json['mentionAll'] ?? bodyMap?['mentionAll']),
      toId: json['toId']?.toString(),
      groupId: json['groupId']?.toString(),
      messageType: mType,
    );
  }

  /// 从消息历史 API（MessageRecordVo）解析
  factory IMessage.fromRecordVo(
    Map<String, dynamic> json, {
    required int chatMessageType,
  }) {
    final contentType = _resolveMessageContentType({
      ...json,
      if (!json.containsKey('messageContentType') &&
          json['messageType'] != null)
        'messageContentType': json['messageType'],
    });
    final bodyMap = _messageBodyMap(json['message']);

    return IMessage(
      fromId:
          json['fromUserId']?.toString() ?? json['fromId']?.toString() ?? '',
      messageTempId: json['messageTempId']?.toString() ??
          json['clientMessageId']?.toString(),
      messageId: json['messageId']?.toString() ?? '',
      messageContentType: contentType,
      messageBody: _parseMessageBody(bodyMap, contentType),
      messageTime: ApiResponse.parseEpochMillis(json['messageTime']),
      readStatus: IMessageReadStatus.UNREAD.code,
      sequence: _parseIntSafely(json['sequence']),
      extra: json['extra'] is Map
          ? Map<String, dynamic>.from(json['extra'])
          : (json['ext'] is Map
              ? Map<String, dynamic>.from(json['ext'])
              : null),
      replyMessage:
          _parseReplyMessage(json['replyMessage'] ?? bodyMap?['replyMessage']),
      toId: chatMessageType == MessageType.singleMessage.code
          ? json['toId']?.toString()
          : null,
      groupId: chatMessageType == MessageType.groupMessage.code
          ? json['groupId']?.toString()
          : null,
      messageType: chatMessageType,
    );
  }

  /// 将对象转换为 JSON 映射
  Map<String, dynamic> toJson() {
    final bodyJson = messageBody?.toJson();
    if (bodyJson != null && replyMessage != null) {
      bodyJson['replyMessage'] = replyMessage!.toJson();
    }
    final Map<String, dynamic> data = {
      'fromId': fromId,
      'messageTempId': messageTempId,
      'messageId': messageId,
      'messageContentType': messageContentType,
      'messageBody': bodyJson,
      'messageTime': messageTime,
      'readStatus': readStatus,
      'sequence': sequence,
      'extra': extra,
      'replyMessage': replyMessage?.toJson(),
      'mentionedUserIds': mentionedUserIds,
      'mentionAll': mentionAll,
      'messageType': messageType,
    };

    if (messageType == MessageType.singleMessage.code) {
      data['toId'] = toId;
    } else if (messageType == MessageType.groupMessage.code) {
      data['groupId'] = groupId;
    }

    return data;
  }

  /// 辅助方法：安全解析整数
  static int _parseIntSafely(dynamic value, {int defaultValue = 0}) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? defaultValue;
    return defaultValue;
  }

  /// 解析消息内容类型（区分会话类型 1000+ 与内容类型 0–999）
  static int _resolveMessageContentType(Map<String, dynamic> json) {
    final raw = _parseIntSafely(json['messageContentType']);
    if (json.containsKey('messageContentType') && raw == 0) {
      return MessageContentType.tip.code;
    }
    if (raw > 0 && raw < 1000) return raw;

    final fromMessageType = _parseIntSafely(json['messageType']);
    if (fromMessageType > 0 && fromMessageType < 1000) {
      return fromMessageType;
    }

    final inferred = _inferContentTypeFromBody(json['messageBody']);
    if (inferred != null) return inferred;

    return MessageContentType.text.code;
  }

  static int? _inferContentTypeFromBody(dynamic body) {
    Map<String, dynamic>? map;
    if (body is Map<String, dynamic>) {
      map = body;
    } else if (body is Map) {
      map = Map<String, dynamic>.from(body);
    } else if (body is String && body.isNotEmpty) {
      return MessageContentType.text.code;
    }
    if (map == null || map.isEmpty) return null;
    if (map.containsKey('text') && map['text'] != null) {
      return MessageContentType.text.code;
    }
    if (map.containsKey('path') ||
        map.containsKey('key') ||
        map.containsKey('url')) {
      return MessageContentType.image.code;
    }
    if (map.containsKey('operationType')) {
      return MessageContentType.groupOperation.code;
    }
    return null;
  }

  /// 根据 messageContentType 解析 messageBody
  static MessageBody? _parseMessageBody(Map<String, dynamic>? json, int? type) {
    if (json == null) return null;

    final resolvedType = type ?? MessageContentType.text.code;
    final contentType = MessageContentType.fromCode(resolvedType);

    switch (contentType) {
      case MessageContentType.tip:
        return SystemMessageBody.fromJson(json);
      case MessageContentType.text:
      case MessageContentType.markdown:
      case MessageContentType.richText:
        return TextMessageBody.fromJson(json);
      case MessageContentType.image:
      case MessageContentType.gif:
        return ImageMessageBody.fromJson(json);
      // 贴纸体是 {id,url,name}，与图片体的 path 不同；按图片解析会拿到空 path → 渲染空白
      case MessageContentType.sticker:
        return StickerMessageBody.fromJson(json);
      case MessageContentType.video:
        return VideoMessageBody.fromJson(json);
      case MessageContentType.audio:
        return AudioMessageBody.fromJson(json);
      case MessageContentType.file:
      case MessageContentType.archive:
      case MessageContentType.document:
        return FileMessageBody.fromJson(json);
      case MessageContentType.location:
        return LocationMessageBody.fromJson(json);
      case MessageContentType.locationShare:
        return LocationShareMessageBody.fromJson(json);
      case MessageContentType.inviteToGroup:
      case MessageContentType.joinApproveGroup:
      case MessageContentType.joinApproveResultGroup:
        return GroupInviteMessageBody.fromJson(json);
      case MessageContentType.complex:
        return ComplexMessageBody.fromJson(json);
      case MessageContentType.recallMessage:
        return RecallMessageBody.fromJson(json);
      case MessageContentType.editMessage:
        return EditMessageBody.fromJson(json);
      case MessageContentType.mergeMessage:
        return MergeMessageBody.fromJson(json);
      case MessageContentType.forward:
        return ForwardMessageBody.fromJson(json);
      case MessageContentType.callRecord:
        return CallRecordMessageBody.fromJson(json);
      case MessageContentType.unknown:
        break;
      default:
        break;
    }
    if (MessageContentType.fromCode(resolvedType).isGroupOperationType) {
      return GroupOperationMessageBody.fromJson(json);
    }
    return null;
  }

  static Map<String, dynamic>? _tryDecode(dynamic val) {
    try {
      if (val == null) return null;
      if (val is Map<String, dynamic>) return val;
      if (val is Map) return Map<String, dynamic>.from(val);
      if (val is String) {
        if (val.isEmpty) return null;
        final decoded = jsonDecode(val);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
        return {'text': val};
      }
      return null;
    } catch (e) {
      if (val is String && val.isNotEmpty) {
        return {'text': val};
      }
      return null;
    }
  }

  static Map<String, dynamic>? _messageBodyMap(dynamic raw) => _tryDecode(raw);

  static ReplyMessageInfo? _parseReplyMessage(dynamic raw) {
    if (raw is Map) {
      return ReplyMessageInfo.fromJson(Map<String, dynamic>.from(raw));
    }
    return null;
  }

  static Map<String, dynamic> _bodyJson(IMessage message) {
    final body = message.messageBody?.toJson() ?? <String, dynamic>{};
    if (message.replyMessage != null) {
      body['replyMessage'] = message.replyMessage!.toJson();
    }
    if (message.mentionedUserIds?.isNotEmpty == true) {
      body['mentionedUserIds'] = message.mentionedUserIds;
    }
    if (message.mentionAll == true) {
      body['mentionAll'] = true;
    }
    return body;
  }

  static bool? _parseNullableBool(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value;
    return value.toString().toLowerCase() == 'true';
  }

  /// 将 Message DTO 转换为 SingleMessage (本地存储用)
  static SingleMessage toSingleMessage(IMessage dto, String ownerId) {
    final toId = dto.toId ?? '';
    return SingleMessage(
      messageId: dto.messageId,
      fromId: dto.fromId,
      toId: toId,
      // 会话身份（本地派生列，服务端不下发）：两个方向都指向对端，供 (peerId, sequence) 索引定位会话
      peerId: SingleMessage.derivePeerId(
        ownerId: ownerId,
        fromId: dto.fromId,
        toId: toId,
      ),
      ownerId: ownerId,
      messageBody: jsonEncode(_bodyJson(dto)),
      messageContentType: dto.messageContentType,
      messageTime: dto.messageTime,
      messageType: dto.messageType,
      readStatus: dto.readStatus,
      sequence: dto.sequence,
      extra: dto.extra != null ? jsonEncode(dto.extra) : '',
      sendStatus: dto.sendStatus.code,
      messageTempId: dto.messageTempId,
    );
  }

  /// 将 Message DTO 转换为 GroupMessage (本地存储用)
  static GroupMessage toGroupMessage(IMessage dto, String ownerId) {
    return GroupMessage(
      messageId: dto.messageId,
      fromId: dto.fromId,
      ownerId: ownerId,
      groupId: dto.groupId ?? '',
      messageBody: jsonEncode(_bodyJson(dto)),
      messageContentType: dto.messageContentType,
      messageTime: dto.messageTime,
      messageType: dto.messageType,
      readStatus: dto.readStatus,
      sequence: dto.sequence,
      extra: dto.extra != null ? jsonEncode(dto.extra) : '',
      sendStatus: dto.sendStatus.code,
      messageTempId: dto.messageTempId,
    );
  }

  /// 从本地 SingleMessage 转换为 Message DTO
  static IMessage fromSingleMessage(SingleMessage message) {
    final Map<String, dynamic>? bodyMap = _tryDecode(message.messageBody);
    return IMessage(
      messageId: message.messageId,
      fromId: message.fromId,
      toId: message.toId,
      messageType: message.messageType,
      messageContentType: message.messageContentType,
      messageBody: _parseMessageBody(bodyMap, message.messageContentType),
      replyMessage: _parseReplyMessage(bodyMap?['replyMessage']),
      messageTime: message.messageTime,
      readStatus: message.readStatus,
      sequence: message.sequence,
      extra:
          message.extra?.isNotEmpty == true ? _tryDecode(message.extra) : null,
      sendStatus: MessageSendStatus.fromCode(message.sendStatus),
      messageTempId: message.messageTempId,
    );
  }

  /// 从本地 GroupMessage 转换为 Message DTO
  static IMessage fromGroupMessage(GroupMessage message) {
    final Map<String, dynamic>? bodyMap = _tryDecode(message.messageBody);
    return IMessage(
      messageId: message.messageId,
      fromId: message.fromId,
      groupId: message.groupId,
      messageType: message.messageType,
      messageContentType: message.messageContentType,
      messageBody: _parseMessageBody(bodyMap, message.messageContentType),
      replyMessage: _parseReplyMessage(bodyMap?['replyMessage']),
      messageTime: message.messageTime,
      readStatus: message.readStatus,
      sequence: message.sequence,
      extra:
          message.extra?.isNotEmpty == true ? _tryDecode(message.extra) : null,
      sendStatus: MessageSendStatus.fromCode(message.sendStatus),
      messageTempId: message.messageTempId,
    );
  }

  /// 获取消息体的文本预览
  String getMessageBodyText() {
    final body = messageBody;
    if (body == null) return '';

    if (body is TextMessageBody) return body.text ?? '';
    if (body is ImageMessageBody) return '[图片]';
    if (body is VideoMessageBody) return '[视频]';
    if (body is AudioMessageBody) return '[语音]';
    if (body is FileMessageBody) return '[文件]';
    if (body is LocationMessageBody) return '[位置]';
    if (body is ComplexMessageBody) return '[复合消息]';
    if (body is GroupInviteMessageBody) return '[群邀请]';
    if (body is SystemMessageBody) return body.text ?? '[系统消息]';
    if (body is RecallMessageBody) return '[撤回消息]';
    if (body is EditMessageBody) return '[编辑消息]';
    if (body is GroupOperationMessageBody) {
      return body.description?.trim().isNotEmpty == true
          ? body.description!.trim()
          : '[群通知]';
    }
    return '[未知类型消息]';
  }

  /// 构建消息请求参数（对齐后端 IMSingleMessage / IMGroupMessage）
  /// 生成客户端临时 ID（乐观发送的本地主键，也是服务端回包的关联键）
  static String newTempId(String fromId) =>
      '${DateTime.now().millisecondsSinceEpoch}-${fromId.hashCode.abs()}-${_tempSeq++}';

  static int _tempSeq = 0;

  /// 构建发送请求体。
  ///
  /// `mentionedUserIds` / `mentionAll` 对应后端 `IMessage` 上的同名字段——此前**根本没传**，
  /// 所以输入框里的 @ 面板看着能用，服务端却收不到任何提及信息：@某人不会产生提醒，
  /// @全体也绕不过群成员策略里的「可@全体」校验（那个开关等于白配）。
  static Map<String, dynamic> buildRequest({
    required String fromId,
    required String targetId,
    required int messageType,
    required MessageBody body,
    required int contentType,
    String? messageTempId,
    int? messageTime,
    List<String>? mentionedUserIds,
    bool mentionAll = false,
    ReplyMessageInfo? replyMessage,
  }) {
    final isGroup = messageType == MessageType.groupMessage.code;
    final mentions = mentionedUserIds ?? const <String>[];

    final bodyJson = body.toJson();
    if (replyMessage != null) {
      // lucky-cloud 将引用信息定义在 ContentMessageBody 内，而不是 IMessage 顶层。
      bodyJson['replyMessage'] = replyMessage.toJson();
    }
    if (isGroup && mentions.isNotEmpty) {
      bodyJson['mentionedUserIds'] = mentions;
    }
    if (isGroup && mentionAll) {
      bodyJson['mentionAll'] = true;
    }

    return {
      'fromId': fromId,
      if (isGroup) 'groupId': targetId else 'toId': targetId,
      'messageType': messageType,
      'messageContentType': contentType,
      'messageBody': bodyJson,
      'messageTime': messageTime ?? DateTime.now().millisecondsSinceEpoch,
      'messageTempId': messageTempId ?? newTempId(fromId),
    };
  }
}

/// 消息体基类
abstract class MessageBody {
  const MessageBody();

  Map<String, dynamic> toJson();
}

/// Reply 引用消息信息
class ReplyMessageInfo {
  final String? messageId;
  final String? fromId;
  final String? previewText;
  final int? messageContentType;

  const ReplyMessageInfo({
    this.messageId,
    this.fromId,
    this.previewText,
    this.messageContentType,
  });

  factory ReplyMessageInfo.fromJson(Map<String, dynamic> json) {
    return ReplyMessageInfo(
      messageId: json['messageId']?.toString(),
      fromId: json['fromId']?.toString(),
      previewText: json['previewText']?.toString(),
      messageContentType: IMessage._parseIntSafely(json['messageContentType']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'messageId': messageId,
      'fromId': fromId,
      'previewText': previewText,
      'messageContentType': messageContentType,
    };
  }
}

/// 文本消息体
class TextMessageBody extends MessageBody {
  final String? text;

  const TextMessageBody({this.text});

  factory TextMessageBody.fromJson(Map<String, dynamic> json) {
    return TextMessageBody(text: json['text']?.toString());
  }

  @override
  Map<String, dynamic> toJson() => {'text': text};

  static TextMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is TextMessageBody) return messageBody;
    return null;
  }
}

/// 图片消息体
class ImageMessageBody extends MessageBody {
  final String? path;
  final String? name;
  final int? size;

  const ImageMessageBody({this.path, this.name, this.size});

  factory ImageMessageBody.fromJson(Map<String, dynamic> json) {
    return ImageMessageBody(
      path: json['path']?.toString() ?? json['key']?.toString(),
      name: json['name']?.toString(),
      size: IMessage._parseIntSafely(json['size']),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        if (path != null) ...{'key': path, 'path': path},
        'name': name,
        'size': size,
      };

  static ImageMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is ImageMessageBody) return messageBody;
    return null;
  }
}

/// 表情包（贴纸）消息体，对应后端 `StickerMessageBody`（messageContentType=130）。
///
/// 字段是 `{id, url, name}` 而**不是** ImageMessageBody 的 `path`——url 由发送端直接内嵌进
/// 消息体（服务端不做 RPC 回查），接收端拿 url 直接渲染即可。
class StickerMessageBody extends MessageBody {
  /// 表情包条目 ID（emojiId）
  final String? id;

  /// 图片地址（发送时内嵌，接收端直接用）
  final String? url;

  /// 表情名称/描述
  final String? name;

  const StickerMessageBody({this.id, this.url, this.name});

  factory StickerMessageBody.fromJson(Map<String, dynamic> json) {
    return StickerMessageBody(
      id: json['id']?.toString(),
      url: json['url']?.toString(),
      name: json['name']?.toString(),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'name': name,
      };

  static StickerMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is StickerMessageBody) return messageBody;
    return null;
  }
}

/// 合并转发消息体，对应后端 `MergeMessageBody`（messageContentType=459）
class MergeMessageBody extends MessageBody {
  /// 被合并的原始消息列表（保持后端下发的原样结构）
  final List<Map<String, dynamic>> messages;

  const MergeMessageBody({this.messages = const []});

  factory MergeMessageBody.fromJson(Map<String, dynamic> json) {
    final raw = json['messages'];
    return MergeMessageBody(
      messages: raw is List
          ? raw.whereType<Map>().map(Map<String, dynamic>.from).toList()
          : const [],
    );
  }

  @override
  Map<String, dynamic> toJson() => {'messages': messages};

  static MergeMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is MergeMessageBody) return messageBody;
    return null;
  }
}

/// 合并转发卡片里的单条记录，对齐 lucky-client `ForwardRecord`。
class ForwardRecord {
  final String fromId;
  final String? name;
  final int messageContentType;
  final Map<String, dynamic> messageBody;
  final int? messageTime;

  const ForwardRecord({
    required this.fromId,
    this.name,
    required this.messageContentType,
    this.messageBody = const {},
    this.messageTime,
  });

  factory ForwardRecord.fromJson(Map<String, dynamic> json) {
    final body = json['messageBody'];
    return ForwardRecord(
      fromId: json['fromId']?.toString() ?? '',
      name: json['name']?.toString(),
      messageContentType:
          int.tryParse(json['messageContentType']?.toString() ?? '') ?? 0,
      messageBody: body is Map ? Map<String, dynamic>.from(body) : const {},
      messageTime: int.tryParse(json['messageTime']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
        'fromId': fromId,
        if (name != null) 'name': name,
        'messageContentType': messageContentType,
        'messageBody': messageBody,
        if (messageTime != null) 'messageTime': messageTime,
      };
}

/// 合并转发消息体（「聊天记录」卡片），对应 [MessageContentType.forward]（340），
/// 与 lucky-client `FORWARD` + `{title, records}` 跨端对齐。
class ForwardMessageBody extends MessageBody {
  final String title;
  final List<ForwardRecord> records;

  const ForwardMessageBody({this.title = '聊天记录', this.records = const []});

  factory ForwardMessageBody.fromJson(Map<String, dynamic> json) {
    final raw = json['records'];
    return ForwardMessageBody(
      title: json['title']?.toString() ?? '聊天记录',
      records: raw is List
          ? raw
              .whereType<Map>()
              .map((e) => ForwardRecord.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }

  @override
  Map<String, dynamic> toJson() =>
      {'title': title, 'records': records.map((e) => e.toJson()).toList()};

  static ForwardMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is ForwardMessageBody) return messageBody;
    return null;
  }
}

/// 通话记录消息体，对应后端 `CallRecordMessageBody`（messageContentType=600）。
///
/// 通话结束后由 im-live 落库并推送，用于在会话流里渲染「通话时长 / 已取消 / 已拒绝 / 未接听」气泡。
/// [initiatorId] 决定渲染成主叫还是被叫视角。
class CallRecordMessageBody extends MessageBody {
  final String? roomId;

  /// 见 [CallMediaType]：1 视频，2 语音
  final int? callMediaType;

  /// 见 [CallResult]：0 已接通 / 1 已取消 / 2 已拒绝 / 3 未接听 / 4 异常结束
  final int? callResult;

  /// 通话时长（秒），未接通为 0
  final int? durationSec;

  /// 发起人 userId
  final String? initiatorId;

  const CallRecordMessageBody({
    this.roomId,
    this.callMediaType,
    this.callResult,
    this.durationSec,
    this.initiatorId,
  });

  factory CallRecordMessageBody.fromJson(Map<String, dynamic> json) {
    return CallRecordMessageBody(
      roomId: json['roomId']?.toString(),
      callMediaType: IMessage._parseIntSafely(json['callMediaType']),
      callResult: IMessage._parseIntSafely(json['callResult']),
      durationSec: IMessage._parseIntSafely(json['durationSec']),
      initiatorId: json['initiatorId']?.toString(),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'roomId': roomId,
        'callMediaType': callMediaType,
        'callResult': callResult,
        'durationSec': durationSec,
        'initiatorId': initiatorId,
      };

  static CallRecordMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is CallRecordMessageBody) return messageBody;
    return null;
  }
}

/// 视频消息体
class VideoMessageBody extends MessageBody {
  final String? path;
  final String? name;
  final int? duration; // seconds
  final int? size;

  const VideoMessageBody({this.path, this.name, this.duration, this.size});

  factory VideoMessageBody.fromJson(Map<String, dynamic> json) {
    return VideoMessageBody(
      path: json['path']?.toString() ?? json['key']?.toString(),
      name: json['name']?.toString(),
      duration: IMessage._parseIntSafely(json['duration']),
      size: IMessage._parseIntSafely(json['size']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      if (path != null) ...{'key': path, 'path': path},
      'name': name,
      'duration': duration,
      'size': size,
    };
  }

  static VideoMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is VideoMessageBody) return messageBody;
    return null;
  }
}

/// 语音消息体
class AudioMessageBody extends MessageBody {
  final String? path;
  final int? duration;
  final int? size;

  /// 语音是否已读（与 lucky-client 的 AudioMessageBody.isRead 对齐）。
  /// 仅对**收到的**语音有意义：未读时气泡旁显示红点，播放后置 true 并持久化。
  /// null 视作未读（后端新消息未带该字段时的默认），自己发的语音永不显示红点。
  final bool? isRead;

  const AudioMessageBody({this.path, this.duration, this.size, this.isRead});

  factory AudioMessageBody.fromJson(Map<String, dynamic> json) {
    return AudioMessageBody(
      path: json['path']?.toString() ?? json['key']?.toString(),
      duration: IMessage._parseIntSafely(json['duration']),
      size: IMessage._parseIntSafely(json['size']),
      isRead: _parseBool(json['isRead']),
    );
  }

  /// 兼容后端可能的 bool / 0-1 / "true" 多种表示；缺省返回 null（区分「未带字段」）。
  static bool? _parseBool(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().toLowerCase();
    return s == 'true' || s == '1';
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      if (path != null) ...{'key': path, 'path': path},
      'duration': duration,
      'size': size,
      if (isRead != null) 'isRead': isRead,
    };
  }

  AudioMessageBody copyWith({bool? isRead}) => AudioMessageBody(
        path: path,
        duration: duration,
        size: size,
        isRead: isRead ?? this.isRead,
      );

  static AudioMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is AudioMessageBody) return messageBody;
    return null;
  }
}

/// 文件消息体
class FileMessageBody extends MessageBody {
  final String? path;
  final String? name;
  final String? suffix;
  final int? size;

  const FileMessageBody({this.path, this.name, this.suffix, this.size});

  factory FileMessageBody.fromJson(Map<String, dynamic> json) {
    return FileMessageBody(
      path: json['path']?.toString() ?? json['key']?.toString(),
      name: json['name']?.toString(),
      suffix: json['suffix']?.toString(),
      size: IMessage._parseIntSafely(json['size']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      if (path != null) ...{'key': path, 'path': path},
      'name': name,
      'suffix': suffix,
      'size': size,
    };
  }

  static FileMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is FileMessageBody) return messageBody;
    return null;
  }
}

/// 位置消息体
class LocationMessageBody extends MessageBody {
  final String? title;
  final String? address;
  final double? latitude;
  final double? longitude;

  const LocationMessageBody({
    this.title,
    this.address,
    this.latitude,
    this.longitude,
  });

  factory LocationMessageBody.fromJson(Map<String, dynamic> json) {
    return LocationMessageBody(
      title: json['title']?.toString(),
      address: json['address']?.toString(),
      latitude: json['latitude'] is num
          ? (json['latitude'] as num).toDouble()
          : double.tryParse(json['latitude']?.toString() ?? ''),
      longitude: json['longitude'] is num
          ? (json['longitude'] as num).toDouble()
          : double.tryParse(json['longitude']?.toString() ?? ''),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  static LocationMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is LocationMessageBody) return messageBody;
    return null;
  }
}

/// 混合消息体（Complex）

/// 实时位置共享信令体(301)：会话内「发起/结束位置共享」卡片。
/// 房间权威状态在 im-lbs Redis,实时坐标不进消息库。
class LocationShareMessageBody extends MessageBody {
  final String? sessionId;
  final String? status; // start / end
  final String? operatorId;

  const LocationShareMessageBody(
      {this.sessionId, this.status, this.operatorId});

  factory LocationShareMessageBody.fromJson(Map<String, dynamic> json) {
    return LocationShareMessageBody(
      sessionId: json['sessionId']?.toString(),
      status: json['status']?.toString(),
      operatorId: json['operatorId']?.toString(),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'sessionId': sessionId,
      'status': status,
      'operatorId': operatorId,
    };
  }
}

class ComplexMessageBody extends MessageBody {
  final List<Part> parts;
  final List<ImageMessageBody> images;
  final List<VideoMessageBody> videos;

  const ComplexMessageBody({
    this.parts = const [],
    this.images = const [],
    this.videos = const [],
  });

  factory ComplexMessageBody.fromJson(Map<String, dynamic> json) {
    return ComplexMessageBody(
      parts: (json['parts'] as List?)
              ?.map((e) => Part.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          [],
      images: (json['images'] as List?)
              ?.map((e) =>
                  ImageMessageBody.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          [],
      videos: (json['videos'] as List?)
              ?.map((e) =>
                  VideoMessageBody.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          [],
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'parts': parts.map((p) => p.toJson()).toList(),
      'images': images.map((i) => i.toJson()).toList(),
      'videos': videos.map((v) => v.toJson()).toList(),
    };
  }
}

/// Part 嵌套类
class Part {
  final String type;
  final Map<String, dynamic>? content;
  final Map<String, dynamic>? meta;

  const Part({required this.type, this.content, this.meta});

  factory Part.fromJson(Map<String, dynamic> json) {
    return Part(
      type: json['type']?.toString() ?? '',
      content: json['content'] as Map<String, dynamic>?,
      meta: json['meta'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() {
    return {'type': type, 'content': content, 'meta': meta};
  }
}

/// 群组邀请消息体
class GroupInviteMessageBody extends MessageBody {
  final String? requestId;
  final String? groupId;
  final String? groupName;
  final String? groupAvatar;
  final String? inviterId;
  final String? inviterName;
  final String? userId;
  final String? userName;
  final int? approveStatus; // 0 待处理，1 已同意，2 已拒绝（IMApproveStatus）

  const GroupInviteMessageBody({
    this.requestId,
    this.groupId,
    this.groupName,
    this.groupAvatar,
    this.inviterId,
    this.inviterName,
    this.userId,
    this.userName,
    this.approveStatus,
  });

  factory GroupInviteMessageBody.fromJson(Map<String, dynamic> json) {
    return GroupInviteMessageBody(
      requestId: json['requestId']?.toString(),
      groupId: json['groupId']?.toString(),
      groupName: json['groupName']?.toString(),
      groupAvatar: json['groupAvatar']?.toString(),
      inviterId: json['inviterId']?.toString(),
      inviterName: json['inviterName']?.toString(),
      userId: json['userId']?.toString(),
      userName: json['userName']?.toString(),
      approveStatus: IMessage._parseIntSafely(json['approveStatus']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'requestId': requestId,
      'groupId': groupId,
      'groupName': groupName,
      'groupAvatar': groupAvatar,
      'inviterId': inviterId,
      'inviterName': inviterName,
      'userId': userId,
      'userName': userName,
      'approveStatus': approveStatus,
    };
  }

  static GroupInviteMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is GroupInviteMessageBody) return messageBody;
    return null;
  }

  bool get isPending => approveStatus == null || approveStatus == 0;

  bool get isApproved => approveStatus == 1;

  bool get isRejected => approveStatus == 2;

  GroupInviteMessageBody copyWith({int? approveStatus}) {
    return GroupInviteMessageBody(
      requestId: requestId,
      groupId: groupId,
      groupName: groupName,
      groupAvatar: groupAvatar,
      inviterId: inviterId,
      inviterName: inviterName,
      userId: userId,
      userName: userName,
      approveStatus: approveStatus ?? this.approveStatus,
    );
  }
}

/// 系统消息体
class SystemMessageBody extends MessageBody {
  final String? text;

  const SystemMessageBody({this.text});

  factory SystemMessageBody.fromJson(Map<String, dynamic> json) {
    return SystemMessageBody(text: json['text']?.toString());
  }

  @override
  Map<String, dynamic> toJson() => {'text': text};

  static SystemMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is SystemMessageBody) return messageBody;
    return null;
  }
}

/// Recall 撤回消息体
class RecallMessageBody extends MessageBody {
  final String? messageId;
  final String? operatorId;
  final String? reason;
  final int? recallTime;
  final String? chatId;
  final int? chatType;

  const RecallMessageBody({
    this.messageId,
    this.operatorId,
    this.reason,
    this.recallTime,
    this.chatId,
    this.chatType,
  });

  factory RecallMessageBody.fromJson(Map<String, dynamic> json) {
    return RecallMessageBody(
      messageId: json['messageId']?.toString(),
      operatorId: json['operatorId']?.toString(),
      reason: json['reason']?.toString(),
      recallTime: IMessage._parseIntSafely(json['recallTime']),
      chatId: json['chatId']?.toString(),
      chatType: IMessage._parseIntSafely(json['chatType']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'messageId': messageId,
      'operatorId': operatorId,
      'reason': reason,
      'recallTime': recallTime,
      'chatId': chatId,
      'chatType': chatType,
    };
  }

  static RecallMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is RecallMessageBody) return messageBody;
    return null;
  }
}

/// Edit 编辑消息体
class EditMessageBody extends MessageBody {
  final String? messageId;
  final String? editorId;
  final int? editTime;
  final int? newMessageContentType;
  final Map<String, dynamic>? newMessageBody;
  final String? oldPreview;
  final String? chatId;
  final int? chatType;

  const EditMessageBody({
    this.messageId,
    this.editorId,
    this.editTime,
    this.newMessageContentType,
    this.newMessageBody,
    this.oldPreview,
    this.chatId,
    this.chatType,
  });

  factory EditMessageBody.fromJson(Map<String, dynamic> json) {
    return EditMessageBody(
      messageId: json['messageId']?.toString(),
      editorId: json['editorId']?.toString(),
      editTime: IMessage._parseIntSafely(json['editTime']),
      newMessageContentType:
          IMessage._parseIntSafely(json['newMessageContentType']),
      newMessageBody: json['newMessageBody'] as Map<String, dynamic>?,
      oldPreview: json['oldPreview']?.toString(),
      chatId: json['chatId']?.toString(),
      chatType: IMessage._parseIntSafely(json['chatType']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'messageId': messageId,
      'editorId': editorId,
      'editTime': editTime,
      'newMessageContentType': newMessageContentType,
      'newMessageBody': newMessageBody,
      'oldPreview': oldPreview,
      'chatId': chatId,
      'chatType': chatType,
    };
  }

  static EditMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is EditMessageBody) return messageBody;
    return null;
  }
}

/// 群组操作消息体（WS 1005 / 内容类型 400-421）
class GroupOperationMessageBody extends MessageBody {
  final int operationType;
  final String groupId;
  final String operatorId;
  final String? targetUserId;
  final String? groupName;
  final String? description;
  final Map<String, dynamic>? extra;

  const GroupOperationMessageBody({
    required this.operationType,
    required this.groupId,
    required this.operatorId,
    this.targetUserId,
    this.groupName,
    this.description,
    this.extra,
  });

  factory GroupOperationMessageBody.fromJson(Map<String, dynamic> json) {
    return GroupOperationMessageBody(
      operationType: IMessage._parseIntSafely(json['operationType']),
      groupId: json['groupId']?.toString() ?? '',
      operatorId: json['operatorId']?.toString() ?? '',
      targetUserId: json['targetUserId']?.toString(),
      groupName: json['groupName']?.toString(),
      description: json['description']?.toString(),
      extra: json['extra'] is Map
          ? Map<String, dynamic>.from(json['extra'] as Map)
          : null,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'operationType': operationType,
        'groupId': groupId,
        'operatorId': operatorId,
        if (targetUserId != null) 'targetUserId': targetUserId,
        if (groupName != null) 'groupName': groupName,
        if (description != null) 'description': description,
        if (extra != null) 'extra': extra,
      };

  static GroupOperationMessageBody? fromMessageBody(MessageBody? messageBody) {
    if (messageBody is GroupOperationMessageBody) return messageBody;
    return null;
  }
}

/// 扩展方法：基于 IMessage 判断类型
extension MessageTypeExtension on IMessage {
  bool get isSingleMessage => messageType == MessageType.singleMessage.code;

  bool get isGroupMessage => messageType == MessageType.groupMessage.code;

  bool get isVideoMessage =>
      messageContentType == MessageContentType.video.code;

  bool get isSystemMessage => messageContentType == MessageContentType.tip.code;

  /// 获取目标 ID（单聊返回 toId，群聊返回 groupId）
  String? get targetId {
    if (isSingleMessage) return toId;
    if (isGroupMessage) return groupId;
    return null;
  }
}
