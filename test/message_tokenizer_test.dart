import 'package:flutter_im/app/services/message_tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 分词口径锁定。
///
/// 索引与查询必须用**同一套**切分规则，否则索引里存的和查询里找的对不上，搜索静默失效。
void main() {
  group('MessageTokenizer.tokenize 索引切分', () {
    test('中文逐字切分（内置分词器不认中文，整段会变成一个 token）', () {
      expect(MessageTokenizer.tokenize('你好世界'), '你 好 世 界');
    });

    test('英文数字按连续段成词并小写', () {
      expect(MessageTokenizer.tokenize('Hello World 123'), 'hello world 123');
    });

    test('中英混排各按各的规则', () {
      expect(MessageTokenizer.tokenize('Hello世界123'), 'hello 世 界 123');
    });

    test('标点与空白一律作分隔符丢弃', () {
      // 两侧都丢标点，所以搜"你好世界"能命中"你好，世界！"
      expect(MessageTokenizer.tokenize('你好，世界！'), '你 好 世 界');
      expect(MessageTokenizer.tokenize('a-b_c'), 'a b c');
    });

    test('日文假名与谚文同样逐字', () {
      expect(MessageTokenizer.tokenize('こんにちは'), 'こ ん に ち は');
      expect(MessageTokenizer.tokenize('안녕'), '안 녕');
    });

    test('纯标点/emoji 无可检索 token', () {
      expect(MessageTokenizer.tokenize('！！！'), '');
      expect(MessageTokenizer.tokenize('😀🎉'), '');
      expect(MessageTokenizer.tokenize(''), '');
    });
  });

  group('MessageTokenizer.buildMatch 查询表达式', () {
    test('多 token → 精确短语（要求依次相邻）', () {
      // 短语语义：搜"好世"能命中"你好世界"，但不会命中"好的世外"
      expect(MessageTokenizer.buildMatch('你好'), '"你 好"');
      expect(MessageTokenizer.buildMatch('世界'), '"世 界"');
    });

    test('单 token → 前缀匹配，支撑增量输入', () {
      expect(MessageTokenizer.buildMatch('hel'), 'hel*');
      expect(MessageTokenizer.buildMatch('你'), '你*');
    });

    test('多 token 不加 * —— FTS4 会忽略引号短语后的 *，加了两个引擎结果就分叉', () {
      // 实测：FTS4 上 `"hel"*` 无结果、FTS5 上能命中。同一 App 在不同设备搜出不同结果
      // 比缺功能更糟，故统一不加。中文按单字索引，部分输入天然是完整短语，无损失。
      expect(MessageTokenizer.buildMatch('你好世'), '"你 好 世"');
      expect(MessageTokenizer.buildMatch('你好世'), isNot(endsWith('*')));
    });

    test('查询与索引同口径：标点被丢弃', () {
      expect(MessageTokenizer.buildMatch('你好，'), '"你 好"');
    });

    test('无有效 token 时返回 null，调用方据此跳过搜索', () {
      expect(MessageTokenizer.buildMatch(''), isNull);
      expect(MessageTokenizer.buildMatch('   '), isNull);
      expect(MessageTokenizer.buildMatch('！@#'), isNull);
      expect(MessageTokenizer.buildMatch('😀'), isNull);
    });

    test('FTS 语法字符不会泄进表达式（无需转义的前提）', () {
      // 非「表意文字/字母数字」的字符在切分阶段就被丢弃，故 token 里不可能出现
      // " * ( ) ^ - : 等 FTS 语法字符，拼出来的表达式永远是合法的。
      for (final dangerous in ['"', '*', '(', ')', '^', '-', ':', 'a"b', 'x*']) {
        final match = MessageTokenizer.buildMatch(dangerous);
        if (match == null) continue;
        // 剥掉我们自己加的语法（短语的包裹引号 / 单 token 的尾部 *），内部必须干净
        final inner = match.startsWith('"')
            ? match.substring(1, match.length - 1)
            : match.substring(0, match.length - 1);
        for (final syntax in ['"', '*', '(', ')', '^']) {
          expect(inner, isNot(contains(syntax)), reason: '$dangerous -> $match');
        }
      }
    });

    test('LIKE 通配符不再是通配符（旧实现搜 % 会返回全部）', () {
      // % 和 _ 在切分阶段被丢弃，不构成任何语义
      expect(MessageTokenizer.buildMatch('%'), isNull);
      expect(MessageTokenizer.buildMatch('_'), isNull);
      expect(MessageTokenizer.buildMatch('50%'), '50*');
    });
  });
}
