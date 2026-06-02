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
  final String memberId;

  /// 用户名称
  final String name;

  /// 头像
  final String avatar;

  /// 性别 (0: 未知, 1: 男, 2: 女)
  final int? gender;

  /// 生日
  final String? birthDay;

  /// 地区
  final String? location;

  /// 个性签名
  final String? selfSignature;

  /// 是否禁言（0 禁言，1 正常，对齐 GroupMemberCommandDto.mute）
  final int? mute;

  /// 群内昵称
  final String? alias;

  /// 角色 (0: 群主, 1: 管理员, 2: 普通成员)
  final int? role;

  /// 加入方式
  final String? joinType;

  const GroupMember({
    required this.memberId,
    required this.name,
    required this.avatar,
    this.gender,
    this.birthDay,
    this.location,
    this.selfSignature,
    this.mute,
    this.alias,
    this.role,
    this.joinType,
  });

  /// 从 JSON 解析
  factory GroupMember.fromJson(Map<String, dynamic> json) {
    return GroupMember(
      memberId: json['memberId']?.toString() ??
          json['userId']?.toString() ??
          '',
      name: json['name']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      gender: _parseIntSafely(json['gender']),
      birthDay: json['birthDay']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      selfSignature: json['selfSignature']?.toString() ?? '',
      mute: _parseIntSafely(json['mute']),
      alias: json['alias']?.toString() ?? '',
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
      'memberId': memberId,
      'name': name,
      'avatar': avatar,
      'gender': gender,
      'birthDay': birthDay,
      'location': location,
      'selfSignature': selfSignature,
      'mute': mute,
      'alias': alias,
      'role': role,
      'joinType': joinType,
    };
  }

  /// 获取显示名称（优先使用群内昵称）
  String get displayName =>
      alias?.isNotEmpty == true ? alias! : (name.isNotEmpty ? name : '未知用户');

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
      if (member.memberId.isEmpty) return;
      result[member.memberId] = member;
    });
    return result;
  }

  /// 在成员 map 中按 userId 查找（兼容 int/string 形式的 ID）
  static GroupMember? findInMap(
    Map<String, GroupMember>? members,
    String userId,
  ) {
    if (members == null || userId.isEmpty) return null;
    final direct = members[userId];
    if (direct != null) return direct;
    for (final entry in members.entries) {
      if (MessageNormalizer.isSameUser(entry.key, userId)) return entry.value;
      if (MessageNormalizer.isSameUser(entry.value.memberId, userId)) {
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
    String? memberId,
    String? name,
    String? avatar,
    int? gender,
    String? birthDay,
    String? location,
    String? selfSignature,
    int? mute,
    String? alias,
    int? role,
    String? joinType,
  }) {
    return GroupMember(
      memberId: memberId ?? this.memberId,
      name: name ?? this.name,
      avatar: avatar ?? this.avatar,
      gender: gender ?? this.gender,
      birthDay: birthDay ?? this.birthDay,
      location: location ?? this.location,
      selfSignature: selfSignature ?? this.selfSignature,
      mute: mute ?? this.mute,
      alias: alias ?? this.alias,
      role: role ?? this.role,
      joinType: joinType ?? this.joinType,
    );
  }

  @override
  String toString() =>
      'GroupMember(memberId: $memberId, name: $displayName, role: $role)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GroupMember &&
          runtimeType == other.runtimeType &&
          memberId == other.memberId;

  @override
  int get hashCode => memberId.hashCode;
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
