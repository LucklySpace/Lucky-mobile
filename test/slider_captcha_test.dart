import 'package:flutter_im/utils/slider_captcha.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SliderCaptchaSigner', () {
    test('签名与后端 SliderCaptchaServiceImpl 的 HMAC 口径一致', () {
      // 期望值由后端同一份算法离线算出：
      //   HmacSHA256(key=token, msg="challengeId|phone|distance|durationMs|track") 的小写 hex
      // payload 的拼接顺序、分隔符 '|' 必须与后端 signaturePayload 逐字一致。
      final signature = SliderCaptchaSigner.sign(
        token: 'test-token',
        challengeId: 'abc123',
        phone: '13800000000',
        distance: 200,
        durationMs: 1200,
        track: '0,0,0;100,2,600;200,0,1200',
      );

      expect(
        signature,
        'fb9be6f4124d234b819d22bf8db14866214562f23e3496105252f7489523fde7',
      );
    });

    test('签名为小写 hex 且长度为 64（SHA-256）', () {
      final signature = SliderCaptchaSigner.sign(
        token: 'k',
        challengeId: 'c',
        phone: 'p',
        distance: 1,
        durationMs: 2,
        track: 't',
      );

      expect(signature.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(signature), isTrue);
    });
  });

  group('SliderCaptchaTrack', () {
    test('编码为 x,y,t;x,y,t 格式', () {
      final track = SliderCaptchaTrack()
        ..sample(x: 0, y: 0, t: 0)
        ..sample(x: 60, y: 3, t: 300)
        ..sample(x: 150, y: 1, t: 700);

      expect(
        track.encode(distance: 150, durationMs: 700),
        '0,0,0;60,3,300;150,1,700',
      );
    });

    test('末点与上报距离不一致时补一个收尾点（后端校验 |lastX - distance| <= 6）', () {
      final track = SliderCaptchaTrack()
        ..sample(x: 0, y: 0, t: 0)
        ..sample(x: 100, y: 0, t: 500);

      expect(
        track.encode(distance: 160, durationMs: 900),
        '0,0,0;100,0,500;160,0,900',
      );
    });

    test('过密的采样点被丢弃（位移 < 2px 且间隔 < 16ms）', () {
      final track = SliderCaptchaTrack()
        ..sample(x: 0, y: 0, t: 0)
        ..sample(x: 1, y: 0, t: 5) // 丢弃
        ..sample(x: 40, y: 0, t: 200);

      expect(track.encode(distance: 40, durationMs: 200), '0,0,0;40,0,200');
    });

    test('轨迹时间戳单调不减（后端拒绝时间回退的轨迹）', () {
      final track = SliderCaptchaTrack()
        ..sample(x: 0, y: 0, t: 0)
        ..sample(x: 50, y: 0, t: 250)
        ..sample(x: 130, y: 0, t: 600);

      final points = track
          .encode(distance: 130, durationMs: 600)
          .split(';')
          .map((p) => int.parse(p.split(',')[2]))
          .toList();

      for (var i = 1; i < points.length; i++) {
        expect(points[i] >= points[i - 1], isTrue);
      }
    });
  });

  group('SliderCaptchaSolution', () {
    test('展开为 SmsSendQueryDto 的字段名', () {
      const solution = SliderCaptchaSolution(
        challengeId: 'cid',
        token: 'tok',
        durationMs: 800,
        distance: 150,
        track: '0,0,0;150,0,800',
        signature: 'sig',
      );

      expect(solution.toQueryParams(), {
        'captchaChallengeId': 'cid',
        'captchaToken': 'tok',
        'captchaDurationMs': 800,
        'captchaDistance': 150,
        'captchaTrack': '0,0,0;150,0,800',
        'captchaSignature': 'sig',
      });
    });
  });
}
