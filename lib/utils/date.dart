import 'package:intl/intl.dart';

import '../config/app_config.dart';

class DateUtil {
  // 格式占位符正则预编译成 static final：formatDate 是消息列表时间标签的热路径，
  // 原先每次调用都新建约 8 个 RegExp（编译开销），滚动时反复触发。此处一次编译、全局复用。
  static final RegExp _yearPattern = RegExp(r'(y+)');
  static final Map<String, RegExp> _fieldPatterns = {
    'M+': RegExp('(M+)'), // 月份（1-12）
    'd+': RegExp('(d+)'), // 日
    'h+': RegExp('(h+)'), // 小时（0-23）
    'm+': RegExp('(m+)'), // 分钟
    's+': RegExp('(s+)'), // 秒
    'q+': RegExp('(q+)'), // 季度（1-4）
    'S': RegExp('(S)'), // 毫秒
  };

  /// 格式化日期对象为指定格式的字符串
  /// [date] 需要格式化的日期对象
  /// [fmt] 格式化字符串，例如 "yyyy-MM-dd hh:mm:ss"
  /// 返回格式化后的日期字符串
  static String formatDate(DateTime date, String fmt) {
    // 各占位符对应的当次值（依赖 date，随调用变化；正则本身已预编译复用）
    final Map<String, int> values = {
      'M+': date.month,
      'd+': date.day,
      'h+': date.hour,
      'm+': date.minute,
      's+': date.second,
      'q+': ((date.month + 2) ~/ 3),
      'S': date.millisecond,
    };

    // 替换年份部分，例如 "yyyy" 或 "yy"
    fmt = fmt.replaceAllMapped(_yearPattern, (Match m) {
      String yearStr = date.year.toString();
      int len = m.group(0)!.length;
      // 根据格式要求截取年份的后几位
      return yearStr.substring(yearStr.length - len);
    });

    // 遍历其他格式标识符，用预编译正则替换
    values.forEach((k, v) {
      fmt = fmt.replaceAllMapped(_fieldPatterns[k]!, (Match m) {
        String val = v.toString();
        // 如果格式标识符长度大于1，则在数字前面补零
        if (m.group(0)!.length > 1) {
          return val.padLeft(m.group(0)!.length, '0');
        } else {
          return val;
        }
      });
    });

    return fmt;
  }

  /// 把可能是「秒级」的时间戳统一成毫秒。
  ///
  /// 后端部分接口下发的是**秒级**时间戳（当代约 1.7e9），若直接交给
  /// [DateTime.fromMillisecondsSinceEpoch] 当毫秒解析，会落到 1970 年（如「70/01/21」）。
  /// 当代**毫秒**级时间戳约 1.7e12，两者差 3 个数量级：以 1e11 为界即可稳妥区分，
  /// 秒级补足到毫秒，毫秒级原样返回，0/无效值不处理。
  static int normalizeToMillis(int timestamp) {
    if (timestamp > 0 && timestamp < 100000000000) {
      return timestamp * 1000;
    }
    return timestamp;
  }

  /// 根据时间戳获取用户友好的时间显示格式
  /// [timestamp] 时间戳（毫秒或秒，内部会自动归一化），例如：DateTime.now().millisecondsSinceEpoch
  /// [timeFormat] 跨年等超出友好范围时回退使用的日期格式，例如 "yy/MM/dd"
  /// [mustIncludeTime] 显示日期时是否必须包含时间（小时和分钟）
  /// 返回友好的时间显示字符串
  static String getTimeToDisplay(
      int timestamp, String timeFormat, bool mustIncludeTime) {
    timestamp = normalizeToMillis(timestamp);
    if (timestamp <= 0) return '';

    final DateTime currentDate = DateTime.now();
    final DateTime srcDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final int deltaTime = currentDate.millisecondsSinceEpoch - timestamp;
    final String timeStr = formatDate(srcDate, 'hh:mm');
    final String timeExtraStr = mustIncludeTime ? ' $timeStr' : '';

    // 1 分钟内（含轻微时钟偏差导致的未来时间）统一显示 "刚刚"
    if (deltaTime < 60 * 1000) return '刚刚';

    // 同一天：只显示时分
    if (isSameDay(currentDate, srcDate)) return timeStr;

    // 按自然日计算天数差，跨月/跨年也正确（原先用 day-of-month 相减，8/1 与 7/31 会算错）
    final int dayDiff =
        getDaysBetween(getStartOfDay(srcDate), getStartOfDay(currentDate));
    if (dayDiff == 1) return '昨天$timeExtraStr';
    if (dayDiff == 2) return '前天$timeExtraStr';

    // 一周内：显示星期几加时间
    if (dayDiff < 7) {
      // Dart 中，weekday 返回 1（星期一）到 7（星期日）
      const List<String> weekDays = [
        '星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'
      ];
      return weekDays[srcDate.weekday - 1] + timeExtraStr;
    }

    // 同一年省略年份，更简洁；跨年才用传入的完整日期格式
    if (currentDate.year == srcDate.year) {
      return formatDate(srcDate, 'MM/dd') + timeExtraStr;
    }
    return formatDate(srcDate, timeFormat) + timeExtraStr;
  }

  /// 判断是否需要显示时间
  /// [currentTime] 当前消息的时间
  /// [prevTime] 上一条消息的时间，如果为 null 则返回 true
  /// [showTime] 显示时间的间隔（分钟），默认为 5 分钟
  static bool shouldDisplayTime(dynamic currentTime, dynamic prevTime,
      {int showTime = AppConfig.messageTimeDisplayInterval}) {
    // 如果 prevTime 为 null，则返回 true
    if (prevTime == null) return true;

    // 将 currentTime 转换为 DateTime 类型（int 统一按秒/毫秒归一化，避免秒级戳算出错误间隔）
    DateTime currentDateTime;
    if (currentTime is int) {
      currentDateTime =
          DateTime.fromMillisecondsSinceEpoch(normalizeToMillis(currentTime));
    } else if (currentTime is DateTime) {
      currentDateTime = currentTime;
    } else {
      throw ArgumentError(
          'currentTime must be either int (timestamp) or DateTime');
    }

    // 将 prevTime 转换为 DateTime 类型
    DateTime prevDateTime;
    if (prevTime is int) {
      prevDateTime =
          DateTime.fromMillisecondsSinceEpoch(normalizeToMillis(prevTime));
    } else if (prevTime is DateTime) {
      prevDateTime = prevTime;
    } else {
      throw ArgumentError(
          'prevTime must be either int (timestamp) or DateTime');
    }

    // 计算当前消息与上一条消息的时间差（分钟）
    return currentDateTime.difference(prevDateTime).inMinutes >= showTime;
  }

  /// 获取当前时间
  static DateTime getCurrentTime() {
    return DateTime.now();
  }

  /// 解析字符串为日期
  static DateTime parseDate(String dateString, {String format = 'yyyy-MM-dd'}) {
    return DateFormat(format).parse(dateString);
  }

  /// 计算两个日期之间的天数差
  static int getDaysBetween(DateTime startDate, DateTime endDate) {
    return endDate.difference(startDate).inDays;
  }

  /// 判断两个日期是否为同一天
  static bool isSameDay(DateTime date1, DateTime date2) {
    return date1.year == date2.year &&
        date1.month == date2.month &&
        date1.day == date2.day;
  }

  /// 获取当前时间的字符串
  static String getCurrentTimeString({String format = 'yyyy-MM-dd HH:mm:ss'}) {
    return formatDate(DateTime.now(), format);
  }

  /// 获取某一天的开始时间（00:00:00）
  static DateTime getStartOfDay(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }

  /// 获取某一天的结束时间（23:59:59）
  static DateTime getEndOfDay(DateTime date) {
    return DateTime(date.year, date.month, date.day, 23, 59, 59);
  }
}

// 示例：如何使用
// void main() {
//   DateTime now = DateTime.now();
//   DateTime fiveMinutesAgo = now.subtract(const Duration(minutes: 5));
//   DateTime threeMinutesAgo = now.subtract(const Duration(minutes: 3));

//   print(shouldDisplayTime(now, fiveMinutesAgo));    // 输出: true（正好5分钟）
//   print(shouldDisplayTime(now, threeMinutesAgo));     // 输出: false（小于5分钟）
//   print(shouldDisplayTime(now, null));                // 输出: true（第一条消息）
//   DateTime now = DateTime.now();
//   print("当前时间格式化: ${formatDate(now, "yyyy-MM-dd hh:mm:ss")}");

//   // 模拟一个过去的时间戳
//   int pastTimestamp =
//       now.subtract(const Duration(days: 2, hours: 3)).millisecondsSinceEpoch;
//   print("友好显示时间: ${getTimeToDisplay(pastTimestamp, "yy/MM/dd", true)}");
// }
