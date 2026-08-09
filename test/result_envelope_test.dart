import 'package:flutter_im/utils/http.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Result.fromJson —— 信封解析', () {
    test('timestamp 是字符串时也能解析成功（后端 Long 走 ToStringSerializer）', () {
      // 后端 JacksonLongIdConfig 把所有 Long 序列化成字符串防精度丢失，
      // 信封里的 timestamp(Long) 收到的就是 "1784087947203" 而非数字。
      // 此前直接塞进 int 字段会抛 TypeError，被外层 catch 吞掉后
      // **每个成功响应都被误判为失败**（登录拿不到公钥的根因）。
      final result = Result<Map<String, dynamic>>.fromJson({
        'code': 200,
        'message': '请求成功',
        'timestamp': '1784087947203',
        'data': {'publicKey': 'MIIBIjAN...'},
      });

      expect(result.isSuccess, isTrue);
      expect(result.code, 200);
      expect(result.timestamp, 1784087947203);
      expect(result.data?['publicKey'], 'MIIBIjAN...');
    });

    test('timestamp 是数字时同样正确', () {
      final result = Result<dynamic>.fromJson({
        'code': 200,
        'message': 'ok',
        'timestamp': 1784087947203,
        'data': null,
      });

      expect(result.isSuccess, isTrue);
      expect(result.timestamp, 1784087947203);
    });

    test('timestamp 缺失/非法时回退当前时间，不抛异常', () {
      final before = DateTime.now().millisecondsSinceEpoch;
      final result = Result<dynamic>.fromJson({
        'code': 0,
        'message': 'ok',
        'timestamp': 'not-a-number',
        'data': null,
      });

      expect(result.isSuccess, isTrue); // code 0 也算成功
      expect(result.timestamp, greaterThanOrEqualTo(before));
    });

    test('业务失败码原样保留', () {
      final result = Result<dynamic>.fromJson({
        'code': 100401,
        'message': '认证失败',
        'timestamp': '1784087947203',
        'data': null,
      });

      expect(result.isSuccess, isFalse);
      expect(result.code, 100401);
      expect(result.message, '认证失败');
    });

    test('data 解析函数抛错时降级为失败 Result 而非崩溃', () {
      final result = Result<int>.fromJson(
        {
          'code': 200,
          'message': 'ok',
          'timestamp': '1784087947203',
          'data': {'x': 1},
        },
        (_) => throw const FormatException('bad'),
      );

      expect(result.isSuccess, isFalse);
      expect(result.message, contains('响应解析失败'));
      // 即便走降级分支，timestamp 也必须是解析好的 int
      expect(result.timestamp, 1784087947203);
    });
  });
}
