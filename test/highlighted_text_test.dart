import 'package:flutter_im/app/ui/widgets/text/highlighted_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// 高亮与搜索的**口径对齐**锁定。
///
/// 这两者一旦不同口径，就会出现「搜得到、却高亮不出来」——用户看到一条结果，
/// 却看不出为什么它被搜出来。
void main() {
  group('HighlightedText.findMatch 与分词同口径', () {
    test('普通子串命中', () {
      final r = HighlightedText.findMatch('你好世界', '好世');
      expect(r, isNotNull);
      expect('你好世界'.substring(r!.start, r.end), '好世');
    });

    test('跨标点命中 —— indexOf 做不到，这是必须自己找的原因', () {
      // 搜索侧把标点当分隔符丢弃，所以"你好世界"能搜到"你好，世界"；
      // 高亮必须同口径，否则这条结果显示出来却没有任何高亮。
      final r = HighlightedText.findMatch('你好，世界', '你好世界');
      expect(r, isNotNull);
      expect('你好，世界'.substring(r!.start, r.end), '你好，世界');
    });

    test('英文大小写不敏感，且高亮还原原文大小写', () {
      final r = HighlightedText.findMatch('Hello World', 'hello');
      expect(r, isNotNull);
      expect('Hello World'.substring(r!.start, r.end), 'Hello');
    });

    test('相邻性：不相邻不算命中（与 FTS 短语查询一致）', () {
      // "好 的 世 外"里 好/世 不相邻，搜"好世"不该命中
      expect(HighlightedText.findMatch('好的世外', '好世'), isNull);
    });

    test('顺序敏感', () {
      expect(HighlightedText.findMatch('你好世界', '界世'), isNull);
    });

    test('命中首个位置', () {
      final r = HighlightedText.findMatch('世界，世界', '世界');
      expect(r!.start, 0);
      expect(r.end, 2);
    });

    test('无有效 token / 无命中时返回 null', () {
      expect(HighlightedText.findMatch('你好', ''), isNull);
      expect(HighlightedText.findMatch('你好', '！！'), isNull);
      expect(HighlightedText.findMatch('', '你好'), isNull);
      expect(HighlightedText.findMatch('你好', '再见'), isNull);
    });

    test('关键词长于正文不越界', () {
      expect(HighlightedText.findMatch('你', '你好世界'), isNull);
    });

    test('emoji 等非 BMP 字符不破坏下标（substring 用 UTF-16 口径）', () {
      const text = '😀你好';
      final r = HighlightedText.findMatch(text, '你好');
      expect(r, isNotNull);
      expect(text.substring(r!.start, r.end), '你好');
    });
  });
}
