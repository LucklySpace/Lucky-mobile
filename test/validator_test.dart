import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_im/utils/validator.dart';

void main() {
  group('Validator', () {
    group('validatePhone', () {
      test('returns null for valid phone', () {
        expect(Validator.validatePhone('13800138000'), isNull);
      });

      test('returns error for empty phone', () {
        expect(Validator.validatePhone(''), equals('请输入手机号'));
      });

      test('returns error for null', () {
        expect(Validator.validatePhone(null), equals('请输入手机号'));
      });

      test('returns error for invalid phone format', () {
        expect(Validator.validatePhone('12345'), equals('请输入正确的手机号格式'));
      });

      test('returns error for phone with letters', () {
        expect(
            Validator.validatePhone('13800abcd0'), equals('请输入正确的手机号格式'));
      });
    });

    group('validateEmail', () {
      test('returns null for valid email', () {
        expect(Validator.validateEmail('test@example.com'), isNull);
      });

      test('returns error for empty email', () {
        expect(Validator.validateEmail(''), equals('请输入邮箱'));
      });

      test('returns error for invalid email', () {
        expect(Validator.validateEmail('not-an-email'),
            equals('请输入正确的邮箱格式'));
      });
    });

    group('validatePassword', () {
      test('returns null for valid password', () {
        expect(Validator.validatePassword('abcdef'), isNull);
        expect(Validator.validatePassword('12345678901234567890'), isNull);
      });

      test('returns error for empty password', () {
        expect(Validator.validatePassword(''), equals('请输入密码'));
      });

      test('returns error for too short password', () {
        expect(Validator.validatePassword('abc'), equals('密码长度6-20位'));
      });

      test('returns error for too long password', () {
        expect(Validator.validatePassword('a' * 21), equals('密码长度6-20位'));
      });

      test('strong password validation', () {
        expect(Validator.validatePassword('abcdef', strong: true),
            equals('密码长度8-20位，需包含字母和数字'));
        expect(Validator.isStrongPassword('abcdefgh1'), isTrue);
        expect(Validator.isStrongPassword('12345678'), isFalse);
      });
    });

    group('validateUrl', () {
      test('returns null for valid URL', () {
        expect(Validator.validateUrl('https://example.com'), isNull);
      });

      test('returns error for invalid URL', () {
        expect(Validator.validateUrl('not-a-url'),
            equals('请输入正确的URL格式'));
      });
    });

    group('validateNickname', () {
      test('returns null for valid nickname', () {
        expect(Validator.validateNickname('小明'), isNull);
      });

      test('returns error for empty nickname', () {
        expect(Validator.validateNickname(''), equals('请输入昵称'));
      });
    });

    group('validateGroupName', () {
      test('returns null for valid group name', () {
        expect(Validator.validateGroupName('我的群聊'), isNull);
      });

      test('returns error for empty group name', () {
        expect(Validator.validateGroupName(''), equals('请输入群名称'));
      });
    });
  });
}
