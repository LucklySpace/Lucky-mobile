/// 一台「已登录设备」（对应服务端 OnlineDeviceVo）。
///
/// 表达的是**此刻还连着的端**（服务端读在线注册表），不是历史登录记录：
/// 对端断网/杀进程后即从列表消失，没有「离线设备」这一状态。
///
/// 注册表按设备分组（MOBILE/DESKTOP/WEB）为键、每组只留最后登录的一台
///（同组互踢即由此而来），故列表最多 3 条，且没有「Dennis 的 MacBook Pro」这种设备名。
class OnlineDevice {
  /// MOBILE 手机端 / DESKTOP 电脑端 / WEB 网页端。每组至多一台，故它也是本条的唯一键
  final String deviceGroup;

  /// android/ios/mac/win/linux/web。踢下线按它定位
  final String deviceType;

  /// 登录时刻（epoch 毫秒）。灰度期老连接的注册表记录无此字段，会是 null
  final int? loginTime;

  /// 是否为本机（服务端按请求方上报的 deviceType 判定）
  final bool current;

  const OnlineDevice({
    required this.deviceGroup,
    required this.deviceType,
    this.loginTime,
    this.current = false,
  });

  factory OnlineDevice.fromJson(Map<String, dynamic> json) {
    final rawLoginTime = json['loginTime'];
    return OnlineDevice(
      deviceGroup: json['deviceGroup']?.toString() ?? '',
      deviceType: json['deviceType']?.toString() ?? '',
      loginTime: rawLoginTime is int
          ? rawLoginTime
          : int.tryParse(rawLoginTime?.toString() ?? ''),
      current: json['current'] == true,
    );
  }

  /// 设备类型的 i18n key（`device.type.*`）。
  ///
  /// 模型只给 key、不给译文：译文属展示层，硬编码中文会让英文用户看到中文设备名，
  /// 且 GetX 缺 key 时静默回退成 key 本身，只有 i18n_parity_test 拦得住。
  String get typeLabelKey {
    const known = {'mac', 'win', 'linux', 'android', 'ios', 'web'};
    final t = deviceType.toLowerCase();
    return known.contains(t) ? 'device.type.$t' : 'device.type.unknown';
  }

  /// 设备分组的 i18n key（`device.group.*`）
  String get groupLabelKey {
    const known = {'mobile', 'desktop', 'web'};
    final g = deviceGroup.toLowerCase();
    return known.contains(g) ? 'device.group.$g' : 'device.group.unknown';
  }
}
