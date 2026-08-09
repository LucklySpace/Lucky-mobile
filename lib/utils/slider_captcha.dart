import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 滑动验证码的轨迹采集与签名（对齐后端 `SliderCaptchaServiceImpl`）。
///
/// 服务端在发短信前会重放校验整条滑动轨迹，任一项不满足即拒绝：
/// - 滑动耗时 ∈ [minDurationMs, maxDurationMs]（默认 300ms ~ 15s）
/// - 滑动距离 ∈ [minDistance, maxDistance]（默认 120 ~ 1000 px）
/// - 轨迹点数 ≥ minTrackPoints（默认 4），格式 `x,y,t;x,y,t;…`
/// - 轨迹末点的 x 与上报 distance 相差 ≤ distanceTolerance（默认 6px）
/// - 轨迹末点的 t 与上报 durationMs 相差 ≤ 300ms
/// - 时间戳单调不减，回退（x 明显变小）的点最多 1 个
/// - 签名 = HMAC-SHA256(key=challenge.token, msg=`challengeId|phone|distance|durationMs|track`)
///
/// 这些阈值来自后端 `SmsCodeProperties.SliderCaptcha` 的默认值；UI 侧的滑轨长度必须
/// 保证实际滑动距离 ≥ [minDistance]，否则再怎么滑都过不了。
class SliderCaptchaTrack {
  /// 后端默认最小滑动距离（px）——滑轨可用行程需不小于此值
  static const int minDistance = 120;

  /// 后端默认最小滑动耗时（ms）
  static const int minDurationMs = 300;

  /// 后端默认最小轨迹采样点数
  static const int minTrackPoints = 4;

  /// 采样点上限，避免轨迹串超长（后端有 maxTrackPayloadLength 限制）
  static const int _maxPoints = 32;

  final List<_TrackPoint> _points = [];

  bool get isEmpty => _points.isEmpty;

  void clear() => _points.clear();

  /// 采样一个轨迹点。
  ///
  /// [x] 为相对滑轨起点的水平位移，[y] 为相对按下位置的垂直偏移，[t] 为距按下时刻的毫秒数。
  /// 与相邻点过于接近（位移 < 2px 且间隔 < 16ms）的采样会被丢弃，避免轨迹被无效点撑爆。
  void sample({required int x, required int y, required int t}) {
    final last = _points.isNotEmpty ? _points.last : null;
    if (last != null && (x - last.x).abs() < 2 && t - last.t < 16) {
      return;
    }
    if (_points.length >= _maxPoints) {
      _points.removeAt(0);
    }
    _points.add(_TrackPoint(x, y, t));
  }

  /// 编码为服务端约定的轨迹串；末点缺失时补一个与上报距离一致的收尾点。
  String encode({required int distance, required int durationMs}) {
    final points = List<_TrackPoint>.from(_points);
    if (points.isEmpty || points.last.x != distance) {
      points.add(_TrackPoint(distance, 0, durationMs));
    }
    return points.map((p) => '${p.x},${p.y},${p.t}').join(';');
  }

  /// 采样点是否已达到服务端下限
  bool get hasEnoughPoints => _points.length + 1 >= minTrackPoints;
}

class _TrackPoint {
  final int x;
  final int y;
  final int t;

  const _TrackPoint(this.x, this.y, this.t);
}

/// 一次完整的滑动验证结果，可直接展开为 `GET /api/auth/sms` 的查询参数。
class SliderCaptchaSolution {
  final String challengeId;
  final String token;
  final int durationMs;
  final int distance;
  final String track;
  final String signature;

  const SliderCaptchaSolution({
    required this.challengeId,
    required this.token,
    required this.durationMs,
    required this.distance,
    required this.track,
    required this.signature,
  });

  /// 按 `SmsSendQueryDto` 的字段名展开
  Map<String, dynamic> toQueryParams() => {
        'captchaChallengeId': challengeId,
        'captchaToken': token,
        'captchaDurationMs': durationMs,
        'captchaDistance': distance,
        'captchaTrack': track,
        'captchaSignature': signature,
      };
}

/// 轨迹签名器
class SliderCaptchaSigner {
  SliderCaptchaSigner._();

  /// HMAC-SHA256(key=token, msg=`challengeId|phone|distance|durationMs|track`)，小写 hex。
  ///
  /// payload 的拼接顺序与分隔符必须与后端 `signaturePayload` 逐字一致。
  static String sign({
    required String token,
    required String challengeId,
    required String phone,
    required int distance,
    required int durationMs,
    required String track,
  }) {
    final payload = '$challengeId|$phone|$distance|$durationMs|$track';
    final hmac = Hmac(sha256, utf8.encode(token));
    return hmac.convert(utf8.encode(payload)).toString();
  }
}
