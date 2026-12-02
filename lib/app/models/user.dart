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

  /// **全字段值相等**——User 是状态模型(挂在 Rx<User> 上驱动 UI)。
  ///
  /// 此前 `==` 只比较 userId,而 GetX 的 `Rx.value` setter 在「新值 == 旧值」时**跳过通知**:
  /// 改完头像/昵称后 getUserInfo 拿回的新 User 与旧值 userId 相同 → 被判相等 → Obx 永不重建,
  /// 表现为「资料改了但界面到重启才刷新」。值相等语义下:任一字段变化才通知、真没变才跳过,
  /// 恰是状态模型该有的行为。(全仓无依赖「仅 userId 相等」的集合用法,已核实。)
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is User &&
          runtimeType == other.runtimeType &&
          userId == other.userId &&
          name == other.name &&
          avatar == other.avatar &&
          gender == other.gender &&
          birthday == other.birthday &&
          location == other.location &&
          selfSignature == other.selfSignature;

  @override
  int get hashCode => Object.hash(
      userId, name, avatar, gender, birthday, location, selfSignature);
}
