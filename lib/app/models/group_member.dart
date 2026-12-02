import '../../config/app_config.dart';

import '../services/message_normalizer.dart';

/// 群聊消息发送者展示信息（昵称 + 可加载的头像 URL）
class GroupSenderDisplay {
  final String name;
  final String avatarUrl;

  const GroupSenderDisplay({
    required this.name,
    this.avatarUrl = '',
  });

  static const unknown = GroupSenderDisplay(name: '未知用户');
}

/// 群成员模型
/// 对应后端 GroupMemberVo
class GroupMember {
  /// 用户ID
  final String userId;

  /// 用户名称
  final String name;

  /// 头像
  final String avatar;

  /// 性别 (0: 未知, 1: 男, 2: 女)
  final int? gender;

  /// 生日
  final String? birthday;

  /// 地区
  final String? location;

  /// 个性签名
  final String? selfSignature;

  /// 是否禁言（0 禁言，1 正常，对齐 GroupMemberCommandDto.mute）
  final int? mute;

  /// 群内昵称
  /// 他在本群的群昵称（公开，全群可见）
  final String? groupNickname;

  /// 我给他设的好友备注（私有，仅本人可见）
  final String? friendRemark;

  /// 角色 (0: 群主, 1: 管理员, 2: 普通成员)
  final int? role;

  /// 加入方式
  final String? joinType;

  const GroupMember({
    required this.userId,
    required this.name,
    required this.avatar,
    this.gender,
    this.birthday,
    this.location,
    this.selfSignature,
    this.mute,
    this.groupNickname,
    this.friendRemark,
    this.role,
    this.joinType,
  });

  /// 从 JSON 解析
  factory GroupMember.fromJson(Map<String, dynamic> json) {
    return GroupMember(
      userId: json['userId']?.toString() ?? json['memberId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      gender: _parseIntSafely(json['gender']),
      birthday: json['birthday']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      selfSignature: json['selfSignature']?.toString() ?? '',
      mute: _parseIntSafely(json['mute']),
      groupNickname: json['groupNickname']?.toString() ?? '',
      friendRemark: json['friendRemark']?.toString() ?? '',
      role: _parseIntSafely(json['role']),
      joinType: json['joinType']?.toString() ?? '',
    );
  }

  /// 辅助方法：安全解析整数
  static int _parseIntSafely(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is bool) return value ? 1 : 0;
    return 0;
  }

  /// 转换为 JSON
  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'name': name,
      'avatar': avatar,
      'gender': gender,
      'birthday': birthday,
      'location': location,
      'selfSignature': selfSignature,
      'mute': mute,
      'groupNickname': groupNickname,
      'friendRemark': friendRemark,
      'role': role,
      'joinType': joinType,
    };
  }

  /// 显示名：好友备注（我给他起的）> 群昵称（他在本群起的）> 用户昵称。
  /// 与桌面端 resolveMemberName 同口径——「我的叫法」压过「他的叫法」，向主流 IM 看齐。
  /// 空串视为未设置（清空时服务端写 NULL，但 JSON 往返可能变空串），故用 isNotEmpty。
  String get displayName => friendRemark?.isNotEmpty == true
      ? friendRemark!
      : (groupNickname?.isNotEmpty == true
          ? groupNickname!
          : (name.isNotEmpty ? name : '未知用户'));

  /// 完整头像 URL（相对路径会拼接 API 域名）
  String get fullAvatar => AppConfig.getFullUrl(avatar);

  /// 解析 `/api/group/member` 响应：支持扁平 map 与 `{ members: {...} }` 两种结构
  static Map<String, GroupMember> parseMembersResponse(dynamic json) {
    if (json is! Map) return {};

    final raw = json['members'] is Map
        ? Map<String, dynamic>.from(json['members'] as Map)
        : Map<String, dynamic>.from(json);

    final result = <String, GroupMember>{};
    raw.forEach((key, value) {
      if (value is! Map) return;
      final memberJson = Map<String, dynamic>.from(value);
      memberJson.putIfAbsent('userId', () => key.toString());
      final member = GroupMember.fromJson(memberJson);
      if (member.userId.isEmpty) return;
      // 用规范化 ID 作键：保证按 fromId 查发送人时走 O(1) 直查（正常雪花 ID 为 no-op）
      result[MessageNormalizer.canonicalUserId(member.userId)] = member;
    });
    return result;
  }

  /// 在成员 map 中按 userId 查找（兼容 int/string 形式的 ID）。
  ///
  /// map 已按 [MessageNormalizer.canonicalUserId] 归一化建键，查询也归一化 → **O(1) 直查**；
  /// 线性回退仅作异常格式的安全网，正常数据永不走到（消除了滚动群消息时每帧的 O(成员数) 扫描）。
  static GroupMember? findInMap(
    Map<String, GroupMember>? members,
    String userId,
  ) {
    if (members == null || userId.isEmpty) return null;
    final direct = members[MessageNormalizer.canonicalUserId(userId)];
    if (direct != null) return direct;
    for (final entry in members.entries) {
      if (MessageNormalizer.isSameUser(entry.key, userId)) return entry.value;
      if (MessageNormalizer.isSameUser(entry.value.userId, userId)) {
        return entry.value;
      }
    }
    return null;
  }

  /// 解析群消息发送者展示信息
  static GroupSenderDisplay resolveSenderDisplay(
    Map<String, GroupMember>? members,
    String senderId,
  ) {
    final member = findInMap(members, senderId);
    if (member != null) {
      return GroupSenderDisplay(
        name: member.displayName,
        avatarUrl: member.fullAvatar,
      );
    }
    if (senderId.isNotEmpty) {
      return GroupSenderDisplay(
        name: '用户$senderId',
        avatarUrl: '',
      );
    }
    return GroupSenderDisplay.unknown;
  }

  /// 是否为群主
  bool get isOwner => role == 0;

  /// 是否为管理员
  bool get isAdmin => role == 1;

  /// 是否为普通成员
  bool get isMember => role == 2;

  /// 是否被禁言（0=禁言，1=正常）
  bool get isMuted => mute == 0;

  GroupMember copyWith({
    String? userId,
    String? name,
    String? avatar,
    int? gender,
    String? birthday,
    String? location,
    String? selfSignature,
    int? mute,
    String? groupNickname,
    String? friendRemark,
    int? role,
    String? joinType,
  }) {
    return GroupMember(
      userId: userId ?? this.userId,
      name: name ?? this.name,
      avatar: avatar ?? this.avatar,
      gender: gender ?? this.gender,
      birthday: birthday ?? this.birthday,
      location: location ?? this.location,
      selfSignature: selfSignature ?? this.selfSignature,
      mute: mute ?? this.mute,
      groupNickname: groupNickname ?? this.groupNickname,
      friendRemark: friendRemark ?? this.friendRemark,
      role: role ?? this.role,
      joinType: joinType ?? this.joinType,
    );
  }

  @override
  String toString() =>
      'GroupMember(userId: $userId, name: $displayName, role: $role)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GroupMember &&
          runtimeType == other.runtimeType &&
          userId == other.userId;

  @override
  int get hashCode => userId.hashCode;
}

/// 群成员角色枚举
enum GroupMemberRole {
  owner(0, '群主'),
  admin(1, '管理员'),
  member(2, '普通成员');

  final int code;
  final String description;

  const GroupMemberRole(this.code, this.description);

  static GroupMemberRole fromCode(int? code) {
    return GroupMemberRole.values.firstWhere(
      (role) => role.code == code,
      orElse: () => GroupMemberRole.member,
    );
  }
}
