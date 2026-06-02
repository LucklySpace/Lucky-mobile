/// 后端 API 响应解析工具
///
/// 约定：
/// - im-business 等 WebFlux 服务：`Result { code, message, data: { items: [...] } }`
/// - im-message 等服务：直接返回 `{ items: [...] }`（无 Result 外壳）
/// - 兼容旧版：data 直接为数组，或按消息类型分组的 Map
class ApiResponse {
  ApiResponse._();

  /// 从 payload 中提取列表项（Map 形式）
  static List<Map<String, dynamic>> extractItemMaps(dynamic json) {
    if (json == null) return const [];

    if (json is List) {
      return json
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    if (json is Map) {
      final map = Map<String, dynamic>.from(json);
      final items = map['items'];
      if (items is List) {
        return items
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }

      // 兼容旧版：{ "1000": [...], "1001": [...] }
      for (final value in map.values) {
        if (value is List && value.isNotEmpty && value.first is Map) {
          return value
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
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

  /// 解析毫秒时间戳（支持 int / ISO-8601 字符串）
  static int parseEpochMillis(dynamic value, {int defaultValue = 0}) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final asInt = int.tryParse(value);
      if (asInt != null) return asInt;
      final dt = DateTime.tryParse(value);
      if (dt != null) return dt.millisecondsSinceEpoch;
    }
    return defaultValue;
  }

  /// 消息历史 API 的 chatType：1 单聊，2 群聊
  static int toHistoryChatType(int messageTypeCode) {
    if (messageTypeCode == 1001) return 2;
    return 1;
  }
}
