/// 后端 API 响应解析工具
///
/// 约定：所有面向客户端的服务都会把返回值包进统一信封 `Result { code, message, timestamp, data }`——
/// WebFlux 服务（im-business / im-message）经 `ResponseHandler`，Servlet 服务（im-auth / im-oss）
/// 经 `GlobalExceptionHandler` 的 `ResponseBodyAdvice`。本工具处理的是**信封内的 data**：
/// - 列表 VO：`data = { items: [...] }`
/// - 兼容旧版：data 直接为数组，或按消息类型分组的 Map
class ApiResponse {
  ApiResponse._();

  /// 从 payload 中提取列表项（Map 形式）
  static List<Map<String, dynamic>> extractItemMaps(dynamic json) {
    if (json == null) return const [];

    if (json is List) {
      return json
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();
    }

    if (json is Map) {
      final map = Map<String, dynamic>.from(json);
      final items = map['items'];
      if (items is List) {
        return items
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
      }

      // 兼容旧版：{ "1000": [...], "1001": [...] }
      for (final value in map.values) {
        if (value is List && value.isNotEmpty && value.first is Map) {
          return value
              .whereType<Map>()
              .map(Map<String, dynamic>.from)
              .toList();
        }
      }
    }

    return const [];
  }

  /// 解析列表 VO → 模型列表
  static List<T> parseList<T>(
    dynamic json,
    T Function(Map<String, dynamic> item) fromJson,
  ) {
    return extractItemMaps(json).map(fromJson).toList();
  }

  /// 解析服务端下发的 epoch 毫秒时间戳。
  ///
  /// 服务端时间字段一律是 **epoch 毫秒**（`MessageRecordVo.messageTime` 是 `Long`），经
  /// `JacksonLongIdConfig` 全局序列化为**数字字符串**（雪花 id 防 JS 精度丢失），故这里
  /// 只需处理数字与纯数字串两种形态。
  ///
  /// 早先服务端发的是 `LocalDateTime` 的**无时区 ISO 串**（值是 UTC）。那种格式在串上看不出时区，
  /// 契约只活在注释里：Dart 的 `DateTime.parse` 对无时区串按**本地时间**解，在 UTC+8 上整体慢
  /// 8 小时——这正是「移动端与桌面端时间对不上」的根因。服务端换成 epoch 毫秒后歧义从根上消失。
  ///
  /// **不要再加回 ISO 解析**：那等于重新允许服务端发带歧义的格式。收到非数字就返回默认值，
  /// 让问题显形，而不是猜一个可能差几小时的值。
  static int parseEpochMillis(dynamic value, {int defaultValue = 0}) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is num) return value.toInt();
    // Long 被全局序列化成数字字符串，故字符串形态是常态而非异常
    if (value is String) return int.tryParse(value) ?? defaultValue;
    return defaultValue;
  }

  /// 消息历史 API 的 chatType：1 单聊，2 群聊
  static int toHistoryChatType(int messageTypeCode) {
    if (messageTypeCode == 1001) return 2;
    return 1;
  }
}
