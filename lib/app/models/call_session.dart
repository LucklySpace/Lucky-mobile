/// im-live 信令模型，对齐后端 `com.xy.lucky.live.entity.Message` 与 `MediaSession`。
///
/// 信令走 im-live 的 `/live` WebSocket（网关对 /live 放行，鉴权下沉到 im-live 的握手 handler，
/// 因此 token 只能走 query）。报文是 JSON，类型见 [CallSignalType]。
library;

import 'package:uuid/uuid.dart';

/// 信令类型，对齐后端 `Constants.MSG_*` 与 `sendMediaSession` 的 `type="mediaSession"`
class CallSignalType {
  CallSignalType._();

  static const String join = 'join';
  static const String leave = 'leave';
  static const String signal = 'signal';
  static const String update = 'update';
  static const String heartbeat = 'heartbeat';

  /// 服务端在 join 后下发的媒体会话描述符
  static const String mediaSession = 'mediaSession';
}

/// 离开原因，对齐后端 `Constants.REASON_*`。
///
/// 通话记录气泡靠它区分「已取消 / 已拒绝 / 已挂断」，不能省。
class CallLeaveReason {
  CallLeaveReason._();

  static const String hangup = 'hangup';
  static const String cancel = 'cancel';
  static const String reject = 'reject';
}

/// 通话媒体类型（join 报文的 mediaType 字段，缺省 video）
class CallMediaKind {
  CallMediaKind._();

  static const String video = 'video';
  static const String voice = 'voice';
}

/// 新建 1:1 通话房间号：`call-p2p-<video|voice>-<uuid>`——自描述（看名即知私聊+视频/语音），uuid 不编码 userId。
///
/// 由主叫生成一次、随 START 上行，被叫从 INVITING 帧回读（不再两端各自按 userId 推算）；入会鉴权改由
/// 服务端按会话参与者判定。前缀须与后端 `Constants.P2P_ROOM_PREFIX`、lucky-client `newP2PRoomId` 逐字一致。
String newP2PRoomId({required bool isVideo}) {
  return 'call-p2p-${isVideo ? CallMediaKind.video : CallMediaKind.voice}-${const Uuid().v4()}';
}

/// LiveKit 连接参数
class LiveKitConnection {
  final String serverUrl;
  final String room;
  final String token;
  final int expiresAt;

  const LiveKitConnection({
    required this.serverUrl,
    required this.room,
    required this.token,
    this.expiresAt = 0,
  });

  factory LiveKitConnection.fromJson(Map<String, dynamic> json) {
    return LiveKitConnection(
      serverUrl: json['serverUrl']?.toString() ?? '',
      room: json['room']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
      expiresAt: int.tryParse(json['expiresAt']?.toString() ?? '') ?? 0,
    );
  }
}

/// 媒体会话描述符，对应后端 `MediaSession`（仅 LiveKit；SRS/WHIP-WHEP 链路已移除）。
class MediaSession {
  /// 媒体后端标识（当前恒为 `livekit`，保留字段作协议接缝）
  final String provider;
  final String roomId;
  final String identity;
  final LiveKitConnection? livekit;

  const MediaSession({
    required this.provider,
    required this.roomId,
    required this.identity,
    this.livekit,
  });

  static const String providerLiveKit = 'livekit';

  bool get isLiveKit => provider == providerLiveKit;

  factory MediaSession.fromJson(Map<String, dynamic> json) {
    final livekit = json['livekit'];
    return MediaSession(
      provider: json['provider']?.toString() ?? '',
      roomId: json['roomId']?.toString() ?? '',
      identity: json['identity']?.toString() ?? '',
      livekit: livekit is Map
          ? LiveKitConnection.fromJson(Map<String, dynamic>.from(livekit))
          : null,
    );
  }
}

/// 一条信令报文，对应后端 `live.entity.Message`
class CallSignal {
  final String type;
  final String? roomId;
  final String? userId;

  /// 事件的归属人（服务端广播时回填，如「谁加入了」）
  final String? ownerId;

  final String? body;
  final String? reason;
  final String? mediaType;

  /// 房间当前成员 userId 列表（join/leave/update 广播时下发）
  final List<String> userIds;

  /// type=mediaSession 时非空
  final MediaSession? mediaSession;

  const CallSignal({
    required this.type,
    this.roomId,
    this.userId,
    this.ownerId,
    this.body,
    this.reason,
    this.mediaType,
    this.userIds = const [],
    this.mediaSession,
  });

  factory CallSignal.fromJson(Map<String, dynamic> json) {
    final rawUserIds = json['userIds'];
    final rawSession = json['mediaSession'];
    return CallSignal(
      type: json['type']?.toString() ?? '',
      roomId: json['roomId']?.toString(),
      userId: json['userId']?.toString(),
      ownerId: json['ownerId']?.toString(),
      body: json['body']?.toString(),
      reason: json['reason']?.toString(),
      mediaType: json['mediaType']?.toString(),
      userIds: rawUserIds is List
          ? rawUserIds.map((e) => e.toString()).toList()
          : const [],
      mediaSession: rawSession is Map
          ? MediaSession.fromJson(Map<String, dynamic>.from(rawSession))
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        if (roomId != null) 'roomId': roomId,
        // userId 服务端一律以握手鉴权身份为准（客户端自报不可信），带上仅为可读性
        if (userId != null) 'userId': userId,
        if (body != null) 'body': body,
        if (reason != null) 'reason': reason,
        if (mediaType != null) 'mediaType': mediaType,
      };
}

/// call.state 帧的会话级状态（与后端 `IMCallState.STATE_*`、lucky-client CallSessionState 逐字对齐）。
class CallSessionState {
  CallSessionState._();

  static const String inviting = 'INVITING';
  static const String ringing = 'RINGING';
  static const String establishing = 'ESTABLISHING';
  static const String active = 'ACTIVE';
  static const String ended = 'ENDED';
}

/// 服务端权威状态帧 call.state（阶段2，VIDEO_MESSAGE(1002) 信封内 type=710）。
///
/// 通话状态的唯一真相：客户端不再自己推导，只镜像本帧。
/// [seq] 在 [callId] 内单调递增——同一 roomId 连续两通电话 seq 各自起算，
/// 乱序防护必须按 callId 为单位、换 callId 重置游标。
class CallStateFrame {
  final String roomId;

  /// 本通电话的唯一实例 id（服务端生成）
  final String callId;

  /// callId 内单调递增版本号，旧帧直接丢弃
  final int seq;

  /// 会话级状态（[CallSessionState] 之一）
  final String sessionState;

  /// 主叫
  final String initiatorId;

  /// video / voice
  final String mediaType;

  /// ENDED 时携带：后端 IMCallResult 码（对齐 [CallResult]）
  final int? endReason;

  /// ESTABLISHING 起随帧下发（仅本人份），可直接连 LiveKit
  final MediaSession? mediaSession;

  /// 每个参与者的子状态 userId → state（INVITED/RINGING/.../CONNECTED）
  final Map<String, String> participants;

  /// 服务端出帧时间（epoch millis）；陈旧来电防御用（重连积压的历史 INVITING 不得再弹窗）
  final int timestamp;

  const CallStateFrame({
    required this.roomId,
    required this.callId,
    required this.seq,
    required this.sessionState,
    required this.initiatorId,
    this.mediaType = CallMediaKind.video,
    this.endReason,
    this.mediaSession,
    this.participants = const {},
    this.timestamp = 0,
  });

  bool get isEnded => sessionState == CallSessionState.ended;

  /// 是否为合法帧（缺 roomId/callId/seq 的帧一律丢弃，不臆造状态）
  bool get isValid => roomId.isNotEmpty && callId.isNotEmpty && seq > 0;

  static CallStateFrame? tryParse(Map<String, dynamic> json) {
    final rawSession = json['mediaSession'];
    final rawParticipants = json['participants'];
    final participants = <String, String>{};
    if (rawParticipants is List) {
      for (final p in rawParticipants) {
        if (p is Map) {
          final userId = p['userId']?.toString() ?? '';
          if (userId.isNotEmpty) {
            participants[userId] = p['state']?.toString() ?? '';
          }
        }
      }
    }
    final frame = CallStateFrame(
      roomId: json['roomId']?.toString() ?? '',
      callId: json['callId']?.toString() ?? '',
      seq: int.tryParse(json['seq']?.toString() ?? '') ?? 0,
      sessionState: json['sessionState']?.toString() ?? '',
      initiatorId: json['initiatorId']?.toString() ?? '',
      mediaType: json['mediaType']?.toString() == CallMediaKind.voice
          ? CallMediaKind.voice
          : CallMediaKind.video,
      endReason: int.tryParse(json['endReason']?.toString() ?? ''),
      mediaSession: rawSession is Map
          ? MediaSession.fromJson(Map<String, dynamic>.from(rawSession))
          : null,
      participants: participants,
      timestamp: int.tryParse(json['timestamp']?.toString() ?? '') ?? 0,
    );
    return frame.isValid ? frame : null;
  }
}
