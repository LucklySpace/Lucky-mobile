import 'package:fast_rsa/fast_rsa.dart';
import 'package:flutter/foundation.dart';

class RSAService {
  static Future<String> encrypt(String plainText, String publicKey) async {
    try {
      String formattedKey = formatPublicKey(publicKey);
      return await RSA.encryptPKCS1v15(plainText, formattedKey);
    } catch (e) {
      debugPrint('\u{1F534} RSA 加密失败: $e');
      return '';
    }
  }

  static Future<String> decrypt(String cipherText, String privateKey) async {
    try {
      return await RSA.decryptPKCS1v15(cipherText, privateKey);
    } catch (e) {
      debugPrint('\u{1F534} RSA 解密失败: $e');
      return '';
    }
  }

  static Future<String> sign(String plainText, String privateKey) async {
    try {
      return await RSA.signPKCS1v15(plainText, Hash.SHA256, privateKey);
    } catch (e) {
      debugPrint('\u{1F534} RSA 签名失败: $e');
      return '';
    }
  }

  static Future<bool> verify(
      String plainText, String signature, String publicKey) async {
    try {
      return await RSA.verifyPKCS1v15(
          signature, plainText, Hash.SHA256, publicKey);
    } catch (e) {
      debugPrint('\u{1F534} RSA 验证失败: $e');
      return false;
    }
  }

  static Future<Map<String, String>?> generateKeyPair(
      {int keySize = 2048}) async {
    try {
      final keyPair = await RSA.generate(keySize);
      return {
        'privateKey': keyPair.privateKey,
        'publicKey': keyPair.publicKey,
      };
    } catch (e) {
      debugPrint('\u{1F534} RSA 密钥对生成失败: $e');
      return null;
    }
  }

  static String formatPublicKey(String key) {
    return '-----BEGIN PUBLIC KEY-----\n$key\n-----END PUBLIC KEY-----';
  }
}
