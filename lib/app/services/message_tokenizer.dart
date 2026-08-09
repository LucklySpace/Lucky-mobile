/// 消息全文检索的分词器。
///
/// ## 为什么要自己分词
///
/// SQLite 的 FTS 内置分词器（simple / unicode61）**不认中文**：它们把连续的 CJK 视为一个整词，
/// "你好世界" 只会产生一个 token，于是搜"世界"永远搜不到。FTS5 的 trigram 分词器可以解决，
/// 但移动端用不了（见下）。
///
/// 故采用与 lucky-client 相同的架构：**写入侧先分好词、以空格串存进 FTS 列**，FTS 只负责
/// token 匹配与位置索引。lucky-client 用 Rust 的 jieba；Dart 没有等价物，本类用**单字切分**。
///
/// ## 为什么是 FTS4 而不是 FTS5
///
/// Android 的**系统** SQLite 不保证编译进 FTS5（Google 自家的 Room 也只提供 @Fts3/@Fts4，
/// 就是这个原因），而 floor 在 Android/iOS 上固定走 sqflite 平台通道＝系统 SQLite。
/// 要 FTS5 就得自带一份 SQLite（原生依赖 + 覆盖全局 databaseFactory），不划算——
/// 而 lucky-client 的架构本就没用到 FTS5 的任何特性（没用 bm25、没用 trigram）。
///
/// ## 为什么是单字而不是二元组(bigram)
///
/// 二元组有个召回洞：CJK 串的**最后一个字**不是任何二元组的开头，"在吗"里搜"吗"会漏——
/// 而中文里单字搜索很常见。单字切分配合 FTS 的**短语查询**（FTS4 存位置信息）可以做到
/// **精确子串**语义：索引 "你 好 世 界"，搜 `"好 世"` 命中（相邻），搜 `"界 世"` 不命中（顺序敏感），
/// 搜"好世"不会命中"好的世外"（不相邻）。索引体积也只有二元组的一半。
class MessageTokenizer {
  const MessageTokenizer._();

  /// 是否为需要**逐字**切分的表意文字（中日韩）。
  ///
  /// 这些文字不用空格分词，内置分词器会把连续的一段当成单个 token，必须逐字拆开。
  static bool isIdeographic(int r) =>
      (r >= 0x4E00 && r <= 0x9FFF) || // CJK 统一表意文字
      (r >= 0x3400 && r <= 0x4DBF) || // 扩展 A
      (r >= 0xF900 && r <= 0xFAFF) || // 兼容表意文字
      (r >= 0x3040 && r <= 0x30FF) || // 日文假名
      (r >= 0xAC00 && r <= 0xD7AF); // 谚文音节

  /// 是否为可直接成词的字符（拉丁字母、数字）。连续的一段作为一个 token。
  static bool isWordChar(int r) =>
      (r >= 0x30 && r <= 0x39) || // 0-9
      (r >= 0x41 && r <= 0x5A) || // A-Z
      (r >= 0x61 && r <= 0x7A); // a-z

  /// 切分出 token 列表：表意文字**逐字**，字母数字**按连续段成词并小写**，其余（标点、空白、
  /// emoji 等）一律作为分隔符丢弃。
  ///
  /// 标点在索引与查询两侧都被丢弃，所以搜"你好世界"能命中"你好，世界"。
  static List<String> _split(String text) {
    final tokens = <String>[];
    final buffer = StringBuffer();

    void flushWord() {
      if (buffer.isNotEmpty) {
        tokens.add(buffer.toString().toLowerCase());
        buffer.clear();
      }
    }

    for (final r in text.runes) {
      if (isIdeographic(r)) {
        flushWord();
        tokens.add(String.fromCharCode(r));
      } else if (isWordChar(r)) {
        buffer.writeCharCode(r);
      } else {
        flushWord();
      }
    }
    flushWord();
    return tokens;
  }

  /// **索引用**：把消息文本切成空格分隔的 token 串，写入 FTS 列。
  ///
  /// 产物只含表意文字单字与小写字母数字词，不含任何 FTS 语法字符——
  /// 这是 [buildMatch] 无需转义的前提。
  static String tokenize(String text) => _split(text).join(' ');

  /// **查询用**：把关键词构造成 MATCH 表达式；无有效 token 时返回 null（调用方应跳过搜索）。
  ///
  /// 产出的表达式在 **FTS4 与 FTS5 上语义完全一致**（已实测），这是刻意的：设备的 SQLite
  /// 带哪个模块由系统决定（见 [MessageSearchIndex]），同一个 App 在不同机器上搜出不同结果
  /// 是比缺功能更糟的问题。
  ///
  /// 两种形态：
  /// - **单 token** → `token*`：前缀匹配，支撑增量输入（打 "hel" 命中 "hello"；
  ///   中文打「你」命中含「你」的消息）。
  /// - **多 token** → `"t1 t2 …"`：精确短语，要求依次相邻 → **精确子串**语义。
  ///
  /// 多 token 时**不能**写成 `"t1 t2"*`：**FTS4 会忽略引号短语后的 `*`**（实测 `"hel"*` 在 FTS4
  /// 上无结果，而 FTS5 能命中），加了只会让两个引擎结果分叉。中文按单字索引，
  /// 「部分输入」天然就是一个完整短语（打「你好世」即精确短语，能命中「你好世界」），
  /// 故不加 `*` 对中文毫无损失；代价仅是「多词查询且**最后一个拉丁词**打了一半」时需补全，
  /// 这在中文 IM 里极罕见，且 FTS4 本就无法表达「短语 + 末词前缀」。
  ///
  /// 不做列限定（`列名:"短语"` 在 FTS3/4 里**不成立**，只能限定单 token）——
  /// 靠建表时的免索引列让 tokens 成为唯一可搜索列，达到同样效果。
  ///
  /// 无需转义：[_split] 已丢弃所有非「表意文字/字母数字」的字符，故 token 里不可能出现
  /// `"`、`*`、`(`、`^`、`-` 等 FTS 语法字符。
  static String? buildMatch(String keyword) {
    final tokens = _split(keyword);
    if (tokens.isEmpty) return null;
    if (tokens.length == 1) return '${tokens.first}*';
    return '"${tokens.join(' ')}"';
  }
}
