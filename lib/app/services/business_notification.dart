/// 业务实时通知（code=903 / BUSINESS_NOTIFICATION）的纯路由逻辑。
///
/// 与服务端 `BusinessNotificationEvent.eventType` 契约对齐——点分命名空间，
/// 客户端据前缀决定刷新哪个本地列表。刻意保持零依赖，便于单测。
/// 服务端取值集中在 `im-business` 的 `NotificationEventType`，发射点为
/// `RelationshipServiceImpl` / `GroupServiceImpl`。
/// 与 lucky-client `src/utils/businessNotification.ts` 同一份逻辑。
library;

/// 业务通知需刷新的本地列表
enum BusinessNotificationTarget {
  /// 好友申请列表
  newFriends,

  /// 联系人列表
  contacts,

  /// 群列表
  groups,

  /// 会话列表（多端同步：本人其他端改了置顶/免打扰/新建/清空）
  conversations,

  /// 已登录设备列表（本人某端登录接入/断开，由 im-connect 下发）
  devices,

  /// 本人资料（昵称/头像）：本人某端改了资料，只同步本人多端
  self,
}

/// 一条业务通知解析出的刷新动作
class BusinessNotificationRoute {
  final BusinessNotificationTarget target;

  /// 是否需要一并刷新群资料
  final bool refreshGroupInfo;

  /// 是否需要一并刷新群成员
  final bool refreshGroupMembers;

  /// 事件涉及的群 ID（仅群事件有值）
  final String? groupId;

  /// 是否还要重拉会话列表。会话标题/头像由服务端会话列表给出（已按「我的备注 > 公共名」解析），
  /// 与群列表是两份数据——改群名/改备注后只刷群列表的话，聊天标题会一直挂着旧名字。
  final bool refreshChats;

  const BusinessNotificationRoute({
    required this.target,
    this.refreshGroupInfo = false,
    this.refreshGroupMembers = false,
    this.groupId,
    this.refreshChats = false,
  });
}

/// 业务通知事件（`BusinessNotificationEvent` 的客户端投影）
class BusinessNotificationEvent {
  final String eventType;
  final String? entityType;
  final String? entityId;
  final String? actorId;
  final String? targetId;

  const BusinessNotificationEvent({
    required this.eventType,
    this.entityType,
    this.entityId,
    this.actorId,
    this.targetId,
  });

  static BusinessNotificationEvent? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final eventType = map['eventType']?.toString();
    if (eventType == null || eventType.isEmpty) return null;

    return BusinessNotificationEvent(
      eventType: eventType,
      entityType: map['entityType']?.toString(),
      entityId: map['entityId']?.toString(),
      actorId: map['actorId']?.toString(),
      targetId: map['targetId']?.toString(),
    );
  }
}

/// eventType → 需刷新的本地列表：
/// - `friend.request.*`  → 好友申请列表
/// - 其余 `friend.*`     → 联系人列表（relation / blacklist / remark 都体现在联系人列表上）
/// - `conversation.*`    → 会话列表（多端同步：置顶/免打扰/新建/清空）
/// - `group.*`           → 群列表（部分事件还需刷新群资料 / 群成员）
/// - `device.*`          → 已登录设备列表（本人某端上/下线）
///
/// 无法识别时返回 null（调用方记日志并跳过）。
BusinessNotificationRoute? resolveBusinessNotificationRoute(
  BusinessNotificationEvent? event,
) {
  final eventType = event?.eventType;
  if (eventType == null || eventType.isEmpty) return null;

  if (eventType.startsWith('friend.request')) {
    return const BusinessNotificationRoute(
      target: BusinessNotificationTarget.newFriends,
    );
  }
  // 兜底整个 friend.* 而非逐个列举 friend.relation：blacklist.changed / remark.updated 都要刷联系人，
  // 逐个列举的写法漏一个就是「服务端广播了、端上静默丢弃」——这两个此前就是这么漏掉的。
  if (eventType.startsWith('friend.')) {
    return BusinessNotificationRoute(
      target: BusinessNotificationTarget.contacts,
      // 改好友备注会改单聊会话标题（服务端会话 VO 按「备注 > 昵称」返回），故一并重拉会话
      refreshChats: eventType.startsWith('friend.remark'),
    );
  }
  // 兜底整个 device.*（当前只有 device.online.changed）：与 friend.* 同理——逐个列举
  // 漏一个就是「服务端广播了、端上静默丢弃」。设备变更只关乎本人多端，故不涉及群/联系人。
  if (eventType.startsWith('device.')) {
    return const BusinessNotificationRoute(
      target: BusinessNotificationTarget.devices,
    );
  }
  // 兜底整个 user.*（当前只有 user.profile.updated）：本人某端改了昵称/头像，只同步本人多端
  if (eventType.startsWith('user.')) {
    return const BusinessNotificationRoute(
      target: BusinessNotificationTarget.self,
    );
  }
  if (eventType.startsWith('conversation.')) {
    return const BusinessNotificationRoute(
      target: BusinessNotificationTarget.conversations,
    );
  }
  if (!eventType.startsWith('group.')) return null;

  const memberPrefixes = ['group.member.', 'group.owner.', 'group.join.'];
  const infoPrefixes = [
    'group.info.',
    'group.setting.',
    'group.announcement.',
    'group.member.',
    'group.owner.',
    'group.dismissed',
  ];

  return BusinessNotificationRoute(
    target: BusinessNotificationTarget.groups,
    // 改群资料（群名/头像）与改我的群备注都会改会话标题——群列表与会话列表是两份数据，必须都刷
    refreshChats: const ['group.info.', 'group.remark.', 'group.dismissed']
        .any(eventType.startsWith),
    refreshGroupMembers: memberPrefixes.any(eventType.startsWith),
    refreshGroupInfo: infoPrefixes.any(eventType.startsWith),
    groupId: _resolveGroupId(event!),
  );
}

/// 群事件的群 ID：优先取 entityId（entityType=group 时即群 ID），回退 targetId
String? _resolveGroupId(BusinessNotificationEvent event) {
  final entityId = event.entityId;
  if (entityId != null && entityId.isNotEmpty) return entityId;
  final targetId = event.targetId;
  return (targetId != null && targetId.isNotEmpty) ? targetId : null;
}
