import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_im/utils/rsa.dart';

void main() {
  group('RSAService', () {
    group('formatPublicKey', () {
      test('wraps key with PEM headers', () {
        const key = 'MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC';
        final formatted = RSAService.formatPublicKey(key);
        expect(formatted, contains('BEGIN PUBLIC KEY'));
        expect(formatted, contains(key));
        expect(formatted, contains('END PUBLIC KEY'));
        expect(formatted, startsWith('-----BEGIN PUBLIC KEY-----'));
        expect(formatted, endsWith('-----END PUBLIC KEY-----'));
      });
    });
  });
}
