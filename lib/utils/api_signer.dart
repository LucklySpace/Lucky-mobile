import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// HTTP 接口签名（对齐 lucky-client Sign.ts）
class ApiSigner {
  static final _random = Random.secure();

  static String generateNonce([int length = 16]) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(length, (_) => chars[_random.nextInt(chars.length)])
        .join();
  }

  static String getTimestamp() =>
      (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();

  static Map<String, String> stringifyParams(Map<String, dynamic> params) {
    final result = <String, String>{};
    for (final entry in params.entries) {
      final val = entry.value;
      if (val == null) continue;
      if (val is String || val is num || val is bool) {
        result[entry.key] = val.toString();
      }
    }
    return result;
  }

  static String calculateSign(
    Map<String, dynamic> rawParams,
    String appSecret,
  ) {
    final params = stringifyParams(rawParams);
    final keys = params.keys
        .where((k) => k.toLowerCase() != 'sign')
        .toList()
      ..sort((a, b) => a.compareTo(b));

    final signString =
        '${keys.map((k) => '$k=${params[k]}').join('&')}&appSecret=$appSecret';

    return md5.convert(utf8.encode(signString)).toString().toUpperCase();
  }

  static Map<String, String> buildSignedParams(
    Map<String, dynamic> bizParams,
    String appId,
    String appSecret,
  ) {
    final commonParams = {
      'appId': appId,
      'timestamp': getTimestamp(),
      'nonce': generateNonce(),
    };

    final allParams = {...commonParams, ...stringifyParams(bizParams)};
    final sign = calculateSign(allParams, appSecret);

    return {...allParams, ...stringifyParams(bizParams), 'sign': sign};
  }
}
