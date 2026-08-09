import 'package:flutter/material.dart';

import '../../../../constants/app_colors.dart';
import '../../../services/message_tokenizer.dart';

/// 把 [text] 中命中 [keyword] 的片段高亮显示（对齐微信搜索结果里的绿色关键词）。
///
/// ## 为什么不用 `text.indexOf(keyword)`
///
/// 那样高亮口径会和搜索口径对不上：搜索侧把标点当分隔符丢弃，所以关键词"你好世界"
/// 能命中正文"你好，世界"——但 `indexOf` 在正文里找不到"你好世界"这个连续子串，
/// 结果就是**搜得到、却高亮不出来**。
///
/// 故这里用与 [MessageTokenizer] 相同的口径：把关键词切成 token 序列，在正文里找
/// **依次相邻**（中间只允许隔着被丢弃的分隔符）的那一段，高亮它的原始区间——
/// 和 FTS 短语查询的语义完全一致。
class HighlightedText extends StatelessWidget {
  const HighlightedText({
    super.key,
    required this.text,
    required this.keyword,
    this.style,
    this.highlightColor,
    this.maxLines,
  });

  final String text;
  final String keyword;
  final TextStyle? style;
  final Color? highlightColor;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final range = _findMatch(text, keyword);
    final baseStyle = style;

    if (range == null) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final hl =
        baseStyle?.copyWith(color: highlightColor ?? AppColors.primary) ??
            TextStyle(color: highlightColor ?? AppColors.primary);

    return Text.rich(
      TextSpan(children: [
        if (range.start > 0) TextSpan(text: text.substring(0, range.start)),
        TextSpan(text: text.substring(range.start, range.end), style: hl),
        if (range.end < text.length) TextSpan(text: text.substring(range.end)),
      ]),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: baseStyle,
    );
  }

  /// 在 [text] 里定位 [keyword] 的**首个**命中区间（原始字符下标）；无命中返回 null。
  ///
  /// 与 [MessageTokenizer] 同口径：只比较「表意文字 / 字母数字」，其余字符视为可跳过的分隔符。
  /// 暴露为静态供测试直接验证这条对齐关系。
  @visibleForTesting
  static ({int start, int end})? findMatch(String text, String keyword) =>
      _findMatch(text, keyword);

  static ({int start, int end})? _findMatch(String text, String keyword) {
    final needle = MessageTokenizer.tokenize(keyword).split(' ')
      ..removeWhere((t) => t.isEmpty);
    if (needle.isEmpty || text.isEmpty) return null;

    // 正文按同口径切分，同时记录每个 token 在原始串中的区间，命中后据此还原高亮范围
    final tokens = <String>[];
    final starts = <int>[];
    final ends = <int>[];
    _scan(text, (token, start, end) {
      tokens.add(token);
      starts.add(start);
      ends.add(end);
    });
    if (tokens.length < needle.length) return null;

    for (var i = 0; i <= tokens.length - needle.length; i++) {
      var matched = true;
      for (var j = 0; j < needle.length; j++) {
        if (tokens[i + j] != needle[j]) {
          matched = false;
          break;
        }
      }
      if (matched) {
        return (start: starts[i], end: ends[i + needle.length - 1]);
      }
    }
    return null;
  }

  /// 按 [MessageTokenizer] 的规则切分，并回调每个 token 及其在原串中的 [start, end)。
  static void _scan(
    String text,
    void Function(String token, int start, int end) emit,
  ) {
    final units = text.codeUnits; // 与 substring 的下标口径一致（UTF-16）
    final buffer = StringBuffer();
    var wordStart = -1;

    void flush(int end) {
      if (buffer.isNotEmpty) {
        emit(buffer.toString().toLowerCase(), wordStart, end);
        buffer.clear();
        wordStart = -1;
      }
    }

    for (var i = 0; i < units.length; i++) {
      final u = units[i];
      if (MessageTokenizer.isIdeographic(u)) {
        flush(i);
        emit(String.fromCharCode(u), i, i + 1);
      } else if (MessageTokenizer.isWordChar(u)) {
        if (buffer.isEmpty) wordStart = i;
        buffer.writeCharCode(u);
      } else {
        flush(i);
      }
    }
    flush(units.length);
  }
}
