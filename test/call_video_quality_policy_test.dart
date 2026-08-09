import 'package:flutter_im/app/services/livekit_media_quality_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart';

void main() {
  const policy = CallVideoQualityPolicy();

  CallVideoQualityProfile? target({
    required ConnectionQuality quality,
    required CallVideoQualityProfile current,
    int poorEvents = 0,
    int stableEvents = 0,
  }) {
    return policy.targetProfile(
      connectionQuality: quality,
      currentProfile: current,
      poorEvents: poorEvents,
      stableEvents: stableEvents,
    );
  }

  group('CallVideoQualityPolicy', () {
    test('默认从 1080p 起步（网络好至少 1080p）', () {
      expect(policy.initialProfile, CallVideoQualityProfile.high);
      expect(CallVideoQualityProfile.high.height, 1080);
    });

    test('poor 未达阈值不降档', () {
      expect(
        target(quality: ConnectionQuality.poor, current: CallVideoQualityProfile.high, poorEvents: 1),
        isNull,
      );
    });

    test('连续 poor 达阈值逐档下降 high→medium→low', () {
      expect(
        target(quality: ConnectionQuality.poor, current: CallVideoQualityProfile.high, poorEvents: 2),
        CallVideoQualityProfile.medium,
      );
      expect(
        target(quality: ConnectionQuality.lost, current: CallVideoQualityProfile.medium, poorEvents: 2),
        CallVideoQualityProfile.low,
      );
    });

    test('已在最低档时不再下降', () {
      expect(
        target(quality: ConnectionQuality.poor, current: CallVideoQualityProfile.low, poorEvents: 5),
        isNull,
      );
    });

    test('连续 stable 达阈值逐档回升 low→medium→high', () {
      expect(
        target(quality: ConnectionQuality.good, current: CallVideoQualityProfile.low, stableEvents: 3),
        CallVideoQualityProfile.medium,
      );
      expect(
        target(quality: ConnectionQuality.excellent, current: CallVideoQualityProfile.medium, stableEvents: 3),
        CallVideoQualityProfile.high,
      );
    });

    test('stable 未达阈值不升档，已在最高档不再上升', () {
      expect(
        target(quality: ConnectionQuality.good, current: CallVideoQualityProfile.low, stableEvents: 2),
        isNull,
      );
      expect(
        target(quality: ConnectionQuality.excellent, current: CallVideoQualityProfile.high, stableEvents: 9),
        isNull,
      );
    });

    test('unknown 不触发切换', () {
      expect(
        target(quality: ConnectionQuality.unknown, current: CallVideoQualityProfile.high, poorEvents: 9, stableEvents: 9),
        isNull,
      );
    });

    test('canSwitch 遵守最小切换间隔', () {
      final base = DateTime(2026, 1, 1, 12, 0, 0);
      expect(policy.canSwitch(null, base), isTrue);
      expect(policy.canSwitch(base, base.add(const Duration(seconds: 7))), isFalse);
      expect(policy.canSwitch(base, base.add(const Duration(seconds: 8))), isTrue);
    });
  });
}
