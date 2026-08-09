import 'package:flutter_im/utils/api_response.dart';
import 'package:flutter_test/flutter_test.dart';

/// 服务端下发时间的解析。
///
/// ## 契约：epoch 毫秒，无歧义
///
/// 服务端时间字段一律是 `Long`（`MessageRecordVo.messageTime`），经 `JacksonLongIdConfig`
/// 全局序列化为**数字字符串**（雪花 id 防 JS 精度丢失）。epoch 是**绝对时刻**，与时区无关。
///
/// 早先服务端发的是 `LocalDateTime` 的**无时区 ISO 串**（如 `2026-07-14T02:29:04.512`，值是 UTC）。
/// 那是构造上的歧义——串上看不出时区，契约只活在注释里，三端都各自解错过：Dart 的
/// `DateTime.parse` 对无时区串按本地时间解，在 UTC+8 上整体慢 8 小时。换成 epoch 后歧义消失。
void main() {
  group('parseEpochMillis', () {
    /// Long 序列化后的常态形态就是数字字符串，不是异常路径。
    test('数字字符串（Long 序列化后的常态）', () {
      expect(ApiResponse.parseEpochMillis('1783996144512'), 1783996144512);
    });

    test('数字形态同样接受', () {
      expect(ApiResponse.parseEpochMillis(1783996144512), 1783996144512);
      expect(ApiResponse.parseEpochMillis(1783996144512.0), 1783996144512);
    });

    /// 这是 epoch 相对 ISO 串的**全部价值**：结果与本机时区无关。
    /// 此前用 ISO 串时，同一份数据在不同时区的机器上会解出不同的时刻。
    test('解析结果不随本机时区变化', () {
      const raw = '1783996144512';
      expect(ApiResponse.parseEpochMillis(raw),
          DateTime.utc(2026, 7, 14, 2, 29, 4, 512).millisecondsSinceEpoch);
    });

    /// ISO 串不再是合法输入：服务端不发了，收到就说明有人把格式改回了带歧义的写法。
    /// 返回默认值让问题显形，而不是猜一个可能差 8 小时的值。
    test('ISO 串不再被解析_返回默认值让问题显形', () {
      expect(ApiResponse.parseEpochMillis('2026-07-14T02:29:04.512'), 0);
      expect(ApiResponse.parseEpochMillis('2026-07-14T02:29:04.512Z'), 0);
    });

    test('空值与非法串返回默认值', () {
      expect(ApiResponse.parseEpochMillis(null), 0);
      expect(ApiResponse.parseEpochMillis('not a date'), 0);
      expect(ApiResponse.parseEpochMillis('', defaultValue: -1), -1);
    });
  });
}
