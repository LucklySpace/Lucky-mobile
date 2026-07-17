import '../../config/app_config.dart';

/// 用户信息模型
/// 对应后端 UserVo
class User {
  /// 用户ID
  final String userId;

  /// 昵称（显示名称）
  final String name;

  /// 头像URL
  final String avatar;

  /// 性别 (0: 未知, 1: 男, 2: 女)
  final int gender;

  /// 生日
  final String? birthday;

  /// 地区
  final String? location;

  /// 个性签名
  final String? selfSignature;

  const User({
    required this.userId,
    required this.name,
    required this.avatar,
    required this.gender,
    this.birthday,
    this.location,
    this.selfSignature,
  });

  /// 从 JSON 解析
  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      userId: json['userId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      gender: json['gender'] is int
          ? json['gender']
          : int.tryParse(json['gender']?.toString() ?? '0') ?? 0,
      birthday: json['birthday']?.toString(),
      location: json['location']?.toString(),
      selfSignature: json['selfSignature']?.toString(),
    );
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
    };
  }

  /// 获取显示名称
  String get displayName => name.isNotEmpty ? name : '未知用户';

  /// 是否为男性
  bool get isMale => gender == 1;

  /// 是否为女性
  bool get isFemale => gender == 2;

  /// 获取完整头像URL
  String get fullAvatar => AppConfig.getFullUrl(avatar);

  @override
  String toString() => 'User(userId: $userId, name: $displayName)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is User &&
          runtimeType == other.runtimeType &&
          userId == other.userId;

  @override
  int get hashCode => userId.hashCode;
}
