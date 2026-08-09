/// 消息相关常量定义
/// 与后端 IMessageType.java 及前端 MessageType.ts 保持一致
/// 参考: lucky-client/src/constants/MessageType.ts

// ==================== 消息类型枚举 ====================

/// IM 协议的**信令 / 信封码**，驱动 WebSocket 顶层路由分发。
///
/// 逐码镜像后端 `com.xy.lucky.core.enums.IMessageType`——码值即线缆契约，两侧必须一致，
/// 任何一侧增删都要同步另一侧。边界（与后端注释同源）：
/// - 消息体的**内容类型**见 [MessageContentType]（text/image/群操作 400-421/消息操作 450-459…）。
/// - **音视频通话子信令**（发起/接听/挂断…）见 [CallType]，走 [videoMessage] 信封内的 `body.type`，
///   不占独立信令码。
/// - 好友、文件、表情反应等经 HTTP + 业务通知 [businessNotification] / [messageOperation] 承载。
enum MessageType {
  // 系统 / 协议
  error(-1, '协议错误/非法数据包'),
  success(0, '成功响应'),

  // 认证 (100-199)
  login(100, '登录'),
  logout(101, '退出登录'),
  loginExpired(102, '登录过期'),
  refreshToken(103, '刷新 Token'),
  forceLogout(104, '强制下线'),
  tokenError(105, 'Token 错误'),
  notLogin(106, '未登录'),
  loginFailedTooManyTimes(107, '登录失败次数过多'),

  // 连接 / 会话 (200-299)
  register(200, '用户注册'),
  connect(201, '建立连接'),
  disconnect(202, '断开连接'),
  heartBeatPing(206, '心跳'),
  heartBeatPong(207, '心跳响应'),
  heartBeatFailed(208, '心跳失败'),
  registerSuccess(209, '注册成功'),
  registerFailed(210, '注册失败'),
  readCursorUpdated(211, '已读游标更新'),

  // 上行确认 (300-399)
  ack(300, '确认'),
  ackResp(301, '确认响应'),
  sendFailed(304, '上行发送失败'),

  // 通知 (900-999)
  systemNotification(900, '系统通知'),
  businessNotification(903, '业务通知'),

  // 消息信封 (1000+)
  singleMessage(1000, '单聊消息'),
  groupMessage(1001, '群聊消息'),
  videoMessage(1002, '音视频通话信令'),
  groupOperation(1005, '群组操作（通用）'),
  messageOperation(1006, '消息操作（通用）'),

  // 保底
  unknown(9999, '未知指令');

  final int code;
  final String description;

  const MessageType(this.code, this.description);

  /// 通过 code 获取 MessageType
  static MessageType fromCode(int code) {
    return MessageType.values.firstWhere(
      (type) => type.code == code,
      orElse: () => MessageType.unknown,
    );
  }

  /// 是否为认证相关类型
  bool get isAuthRelated => code >= 100 && code <= 107;

  /// 是否为连接/会话相关类型
  bool get isConnectionRelated => code >= 200 && code <= 211;

  /// 是否为消息信封类型
  bool get isMessageType => code >= 1000 && code <= 1006;
}

// ==================== 音视频通话子信令 ====================

/// 音视频通话（RTC/WebRTC）子信令。
///
/// 通话链路统一走 [MessageType.videoMessage]（1002）信封投递，具体动作由消息体的 `type` 字段区分——
/// 即本枚举。它是「消息体子类型」而非顶层信令码，故与 [MessageType] 分离，对齐后端 IMessageType
/// 的边界声明与 lucky-client 的 CallType.ts。码值 700-708 与历史一致。
enum CallType {
  rtcStartAudioCall(700, '发起语音通话'),
  rtcStartVideoCall(701, '发起视频通话'),
  rtcAccept(702, '接受通话'),
  rtcReject(703, '拒绝通话'),
  rtcCancel(704, '取消通话'),
  rtcFailed(705, '通话失败'),
  rtcHangup(706, '挂断通话'),
  rtcCandidate(707, '同步 Candidate'),
  rtcOffline(708, '对方离线'),

  /// 被叫来电 UI 已弹出的回执（上行）——阶段2 权威状态机据此 INVITING→RINGING
  rtcRinging(709, '被叫已振铃'),

  /// 服务端权威状态帧 call.state（下行，server-authored），对齐后端 IMCallSignalType.CALL_STATE
  rtcCallState(710, '权威通话状态'),

  /// 查询权威状态（上行）：断线重连/久无帧时拉当前快照，服务端向本人重发最新帧
  rtcStateSync(711, '查询权威状态'),

  /// 通话中切到语音（上行，对齐微信）：会话 mediaType 降级 voice，双方关摄像头
  rtcSwitchToVoice(712, '切到语音'),

  unknown(-1, '未知通话信令');

  final int code;
  final String description;

  const CallType(this.code, this.description);

  /// 通过 code 获取 CallType
  static CallType fromCode(int? code) {
    if (code == null) return CallType.unknown;
    return CallType.values.firstWhere(
      (type) => type.code == code,
      orElse: () => CallType.unknown,
    );
  }
}

/// 通话媒体类型，对应后端 `com.xy.lucky.core.enums.IMCallMediaType`
enum CallMediaType {
  video(1, '视频通话'),
  voice(2, '语音通话');

  final int code;
  final String description;

  const CallMediaType(this.code, this.description);
}

/// 通话结果，对应后端 `com.xy.lucky.core.enums.IMCallResult`
enum CallResult {
  completed(0, '已接通并正常结束'),
  canceled(1, '主叫在对方接听前取消'),
  rejected(2, '被叫拒绝'),
  noAnswer(3, '无人接听/超时'),
  failed(4, '异常结束（断线等）'),

  /// 被叫忙线——主叫「对方忙线中」/被叫「忙线未接听」（对齐微信）
  busy(5, '对方忙线中');

  final int code;
  final String description;

  const CallResult(this.code, this.description);

  /// 解析 call.state 帧的 endReason；空/未知回退 failed（与后端 IMCallResult.fromCode 同口径）
  static CallResult fromCode(int? code) {
    if (code == null) return CallResult.failed;
    return CallResult.values.firstWhere(
      (r) => r.code == code,
      orElse: () => CallResult.failed,
    );
  }
}

// ==================== 消息内容类型枚举 ====================

/// 消息内容类型枚举
/// 对应后端 IMessageContentType.java 与 lucky-client MessageContentType.ts
enum MessageContentType {
  // ========== 系统 / 提示 ==========
  tip(0, '系统提示'),

  // ========== 文本类（1-99）==========
  text(1, '纯文本'),
  markdown(2, 'Markdown 文本'),
  richText(3, '富文本（带样式/HTML）'),

  // ========== 媒体（100-199）==========
  image(100, '图片'),
  gif(101, '动画图片(GIF/WebP)'),
  video(110, '视频'),
  audio(120, '语音/音频'),
  sticker(130, '贴纸 / 表情包'),

  // ========== 文件 / 二进制（200-299）==========
  file(200, '文件（通用）'),
  archive(201, '压缩包'),
  document(202, '文档（pdf/doc/xlsx 等）'),

  // ========== 富媒体 / 结构化内容（300-399）==========
  location(300, '位置 / 地理位置信息'),
  locationShare(301, '实时位置共享信令(发起/结束卡片,房间状态在 im-lbs)'),
  contactCard(310, '名片 / 联系人卡片'),
  urlPreview(320, '链接预览（网页摘要）'),
  poll(330, '投票 / 问卷'),
  forward(340, '转发内容（封装）'),

  // ========== 群组（400-421）==========
  createGroup(400, '创建群组'),
  inviteToGroup(401, '群组邀请'),
  joinGroup(402, '成员加入群组'),
  leaveGroup(403, '主动退出群组'),
  kickFromGroup(404, '移除群成员'),
  promoteToAdmin(405, '设置管理员'),
  demoteFromAdmin(406, '取消管理员'),
  transferGroupOwner(407, '移交群主'),
  setGroupInfo(408, '修改群信息'),
  setGroupAnnouncement(409, '设置群公告'),
  setGroupJoinMode(410, '设置群加入方式'),
  approveJoinRequest(411, '批准入群申请'),
  rejectJoinRequest(412, '拒绝入群申请'),
  joinApproveGroup(413, '群组加入审批'),
  joinApproveResultGroup(414, '群组加入审批结果'),
  muteMember(415, '单人禁言'),
  unmuteMember(416, '取消禁言'),
  muteAll(417, '全员禁言'),
  unmuteAll(418, '取消全员禁言'),
  setMemberRole(419, '设置群成员角色'),
  removeGroup(420, '解散/删除群组'),
  groupOperation(421, '群组操作（通用）'),

  // ========== 消息操作（450-459）==========
  sendMessage(450, '发送消息'),
  editMessage(451, '编辑消息'),
  deleteMessage(452, '删除消息'),
  recallMessage(453, '撤回消息'),
  markRead(456, '已读回执'),
  typing(457, '正在输入'),
  mergeMessage(459, '合并消息'),

  // ========== 混合（500）==========
  complex(500, '混合消息（多类型组合）'),

  // ========== 通话记录（600）==========
  callRecord(600, '通话记录'),

  // ========== 保底 ==========
  unknown(999, '未知类型（保底）'),
  ;

  final int code;
  final String description;

  const MessageContentType(this.code, this.description);

  /// 通过 code 获取 MessageContentType
  static MessageContentType fromCode(int code) {
    return MessageContentType.values.firstWhere(
      (type) => type.code == code,
      orElse: () => MessageContentType.unknown,
    );
  }

  /// 是否为文本类消息（code 1-99）
  bool get isTextType => code >= 1 && code <= 99;

  /// 是否为媒体类消息（code 100-199）
  bool get isMediaType => code >= 100 && code <= 199;

  /// 是否为文件类消息（code 200-299）
  bool get isFileType => code >= 200 && code <= 299;

  /// 是否为富媒体/结构化内容消息（code 300-399）
  bool get isRichMediaType => code >= 300 && code <= 399;

  /// 是否为群组操作类消息（code 400-421）
  bool get isGroupOperationType => code >= 400 && code <= 421;

  /// 是否为消息操作类（code 450-459）
  bool get isMessageOperationType => code >= 450 && code <= 459;
}

// ==================== 消息状态枚举 ====================

/// 消息已读状态枚举
enum MessageStatus {
  // ignore: constant_identifier_names
  UNREAD(0, '未读'),
  // ignore: constant_identifier_names
  ALREADY_READ(1, '已读'),
  // ignore: constant_identifier_names
  RECALL(2, '已撤回');

  final int code;
  final String description;

  const MessageStatus(this.code, this.description);

  /// 通过 code 获取 MessageStatus
  static MessageStatus fromCode(int code) {
    return MessageStatus.values.firstWhere(
      (status) => status.code == code,
      orElse: () => MessageStatus.UNREAD,
    );
  }
}

/// 兼容旧版本的别名
typedef IMessageReadStatus = MessageStatus;

// ==================== 消息发送状态枚举 ====================

/// 消息状态枚举
enum MessageSendCode {
  success(0, '成功'),
  failed(1, '失败'),
  sending(2, '发送中'),
  other(3, '其它异常');

  final int code;
  final String description;

  const MessageSendCode(this.code, this.description);

  /// 通过 code 获取 MessageSendCode
  static MessageSendCode fromCode(int code) {
    return MessageSendCode.values.firstWhere(
      (status) => status.code == code,
      orElse: () => MessageSendCode.other,
    );
  }
}

// ==================== 视频通话相关枚举 ====================

/// 视频通话主被叫枚举
enum VideoMaster {
  caller(0, '呼叫方'),
  accept(1, '接收方');

  final int code;
  final String description;

  const VideoMaster(this.code, this.description);

  /// 通过 code 获取 VideoMaster
  static VideoMaster fromCode(int code) {
    return VideoMaster.values.firstWhere(
      (master) => master.code == code,
      orElse: () => VideoMaster.caller,
    );
  }
}

/// 视频通话连接状态枚举
enum ConnectionStatus {
  connecting(100, '正在连接'),
  disconnected(200, '未连接'),
  connected(300, '连接中'),
  connectionRefused(400, '拒绝连接'),
  connectionLost(500, '连接断开'),
  cancelled(600, '取消连接'),
  closed(700, '连接关闭'),
  error(800, '连接错误');

  final int code;
  final String description;

  const ConnectionStatus(this.code, this.description);

  /// 通过 code 获取 ConnectionStatus
  static ConnectionStatus fromCode(int code) {
    return ConnectionStatus.values.firstWhere(
      (status) => status.code == code,
      orElse: () => ConnectionStatus.error,
    );
  }

  /// 是否为已连接状态
  bool get isConnected => this == ConnectionStatus.connected;

  /// 是否为断开状态
  bool get isDisconnected =>
      this == ConnectionStatus.disconnected ||
      this == ConnectionStatus.connectionLost ||
      this == ConnectionStatus.closed;

  /// 是否为错误状态
  bool get isError =>
      this == ConnectionStatus.error ||
      this == ConnectionStatus.connectionRefused;
}
