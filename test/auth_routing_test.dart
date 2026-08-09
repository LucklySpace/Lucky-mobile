import 'package:flutter_im/app/models/auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('login response requires the new websocket routing contract', () {
    final response = LoginResponse.fromJson({
      'accessToken': 'token',
      'userId': '42',
      'region': 'ap-sg',
      'wsEndpoint': 'wss://ws-sg-01.luckyweb.net/im',
      'wsFallbackEndpoints': [
        'wss://ws-sg-01.luckyweb.net/im',
        'https://invalid.example.com/im',
        'wss://ws-sg-02.luckyweb.net/im',
      ],
    });

    expect(response.requireWebSocketEndpoints(), [
      'wss://ws-sg-01.luckyweb.net/im',
      'wss://ws-sg-02.luckyweb.net/im',
    ]);
  });

  test('missing primary websocket endpoint is rejected', () {
    final response = LoginResponse.fromJson({
      'accessToken': 'token',
      'userId': '42',
      'region': 'ap-sg',
    });
    expect(response.requireWebSocketEndpoints, throwsFormatException);
  });
}
