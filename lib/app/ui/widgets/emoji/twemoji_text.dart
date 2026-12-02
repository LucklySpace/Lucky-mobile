import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../utils/twemoji.dart';

/// 用 Twemoji 图片替换文本中 emoji 的富文本组件，保证 iOS/Android/桌面端字形一致。
///
/// 把字符串按 Unicode 素簇（grapheme cluster）切开，命中 Twemoji 资源的素簇渲染成 inline SVG、
/// 其余当普通文字。emoji 大小取当前字号（略放大一点点更贴近字符视觉尺寸）。
///
/// 未命中的素簇（罕见新码点/普通字符）走原生渲染——即便 [Twemoji.init] 尚未完成、
/// [Twemoji.has] 全为 false，整段也会优雅退化成纯原生文本，不会缺字。
class TwemojiText extends StatelessWidget {
  const TwemojiText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  /// emoji 图相对字号的放大系数（原生 emoji 视觉上比等号字号略大，图片补偿一下）
  static const double _emojiScale = 1.2;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final fontSize = effectiveStyle.fontSize ?? 14;
    final emojiSize = fontSize * _emojiScale;

    // 没有任何 emoji 命中时直接用普通 Text，省掉 RichText 开销（绝大多数消息都是纯文字）
    final spans = _buildSpans(text, emojiSize);
    if (spans == null) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    return Text.rich(
      TextSpan(style: effectiveStyle, children: spans),
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }

  /// 返回 span 列表；若整段没有可图片化的 emoji，返回 null（调用方走纯 Text 快路径）。
  List<InlineSpan>? _buildSpans(String source, double emojiSize) {
    if (!hasEmoji(source)) return null;
    return buildInlineSpans(source, emojiSize: emojiSize);
  }

  /// 字符串里是否含可图片化的 emoji（供调用方决定走快路径还是 RichText）。
  ///
  /// 先做一趟廉价的 code unit 预判：绝大多数消息是纯 ASCII / 中文 / 常见标点，其码元不落在任何
  /// emoji 区间，可直接返回 false，省掉昂贵的 `source.characters` 素簇分割（滚动热路径）。
  /// 只有可能含 emoji 的串才走精确的素簇遍历。
  static bool hasEmoji(String source) {
    if (!_mightContainEmoji(source)) return false;
    for (final grapheme in source.characters) {
      if (Twemoji.has(grapheme)) return true;
    }
    return false;
  }

  /// 廉价预判：扫描 UTF-16 码元，命中任一 emoji 可能区间即返回 true（宁可多走一次精确遍历，
  /// 也不漏判）。命中判定是精确遍历的**超集**——即便这里误报，最终由 [Twemoji.has] 兜底；
  /// 而对纯文本/中文这类不含下列区间的串，O(n) 扫码元且零分配，远快于素簇分割。
  static bool _mightContainEmoji(String source) {
    for (int i = 0; i < source.length; i++) {
      final c = source.codeUnitAt(i);
      if (c >= 0xD800 && c <= 0xDBFF) return true; // 高代理项：所有 >U+FFFF 的 emoji
      if (c >= 0x2100 && c <= 0x2BFF) return true; // ™ ℹ 箭头/各类符号/dingbats
      if (c == 0x203C || c == 0x2049) return true; // ‼ ⁉
      if (c == 0x00A9 || c == 0x00AE) return true; // © ®
      if (c == 0xFE0F || c == 0x20E3) return true; // 变体选择符 / keycap 组合
      if (c == 0x3030 || c == 0x303D) return true; // 〰 〽
      if (c >= 0x3297 && c <= 0x3299) return true; // ㊗ ㊙
    }
    return false;
  }

  /// 把一段纯文本切成「文本 + emoji 图」的 inline span 列表。
  ///
  /// 供 [TwemojiText] 内部用，也供 text_bubble 的 URL 解析器复用（对每个非 URL 文本段调用它，
  /// 这样带链接的消息里 emoji 同样图片化）。
  static List<InlineSpan> buildInlineSpans(
    String source, {
    required double emojiSize,
    TextStyle? emojiFallbackStyle,
  }) {
    final spans = <InlineSpan>[];
    final buffer = StringBuffer();

    void flushText() {
      if (buffer.isNotEmpty) {
        spans.add(TextSpan(text: buffer.toString()));
        buffer.clear();
      }
    }

    for (final grapheme in source.characters) {
      if (Twemoji.has(grapheme)) {
        flushText();
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SvgPicture.asset(
              Twemoji.assetPath(grapheme),
              width: emojiSize,
              height: emojiSize,
              // 资源缺失/解析异常时回退成原生字符，绝不缺字
              placeholderBuilder: (_) =>
                  Text(grapheme, style: emojiFallbackStyle),
            ),
          ),
        );
      } else {
        buffer.write(grapheme);
      }
    }

    flushText();
    return spans;
  }
}

/// 单个 emoji 的图片（用于表情面板格子等只显示一个 emoji 的场景）。
class TwemojiImage extends StatelessWidget {
  const TwemojiImage(this.emoji, {super.key, this.size = 26});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!Twemoji.has(emoji)) {
      // 没有资源就原生渲染
      return Text(emoji, style: TextStyle(fontSize: size));
    }
    return SvgPicture.asset(
      Twemoji.assetPath(emoji),
      width: size,
      height: size,
      placeholderBuilder: (_) => Text(emoji, style: TextStyle(fontSize: size)),
    );
  }
}
