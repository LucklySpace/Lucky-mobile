import 'package:livekit_client/livekit_client.dart';

/// LiveKit 视频通话的自适应画质策略。
///
/// 默认优先 1080p；网络持续变差时沿 1080p → 720p → 360p 逐档下降，网络恢复稳定后再逐档回升。
/// 降级/恢复判断只依赖 LiveKit 上报的连接质量，不额外做主动探测，避免通话中增加流量和耗电。
enum CallVideoQualityProfile {
  low(
    rank: 0,
    height: 360,
    labelKey: 'call.quality_360p',
    parameters: VideoParametersPresets.h360_169,
    simulcastLayers: [
      VideoParametersPresets.h180_169,
    ],
  ),
  medium(
    rank: 1,
    height: 720,
    labelKey: 'call.quality_720p',
    parameters: VideoParametersPresets.h720_169,
    simulcastLayers: [
      VideoParametersPresets.h180_169,
      VideoParametersPresets.h360_169,
    ],
  ),
  high(
    rank: 2,
    height: 1080,
    labelKey: 'call.quality_1080p',
    parameters: VideoParametersPresets.h1080_169,
    simulcastLayers: [
      VideoParametersPresets.h180_169,
      VideoParametersPresets.h360_169,
      VideoParametersPresets.h720_169,
    ],
  );

  const CallVideoQualityProfile({
    required this.rank,
    required this.height,
    required this.labelKey,
    required this.parameters,
    required this.simulcastLayers,
  });

  /// 档位序（low=0 < medium=1 < high=2），用于逐档步进。
  final int rank;
  final int height;
  final String labelKey;
  final VideoParameters parameters;
  final List<VideoParameters> simulcastLayers;

  /// 相邻上/下一档；到顶/到底返回 null。
  CallVideoQualityProfile? _stepped(int delta) {
    final targetRank = rank + delta;
    for (final profile in CallVideoQualityProfile.values) {
      if (profile.rank == targetRank) return profile;
    }
    return null;
  }

  CameraCaptureOptions cameraCaptureOptions({
    CameraPosition cameraPosition = CameraPosition.front,
    String? deviceId,
  }) {
    return CameraCaptureOptions(
      cameraPosition: cameraPosition,
      deviceId: deviceId,
      maxFrameRate: 30,
      params: parameters,
    );
  }

  VideoPublishOptions get publishOptions => VideoPublishOptions(
        simulcast: true,
        videoEncoding: parameters.encoding,
        videoSimulcastLayers: simulcastLayers,
        degradationPreference: DegradationPreference.balanced,
      );
}

class CallVideoQualityPolicy {
  const CallVideoQualityPolicy({
    this.poorEventsBeforeDowngrade = 2,
    this.stableEventsBeforeUpgrade = 3,
    this.minSwitchInterval = const Duration(seconds: 8),
  });

  final int poorEventsBeforeDowngrade;
  final int stableEventsBeforeUpgrade;
  final Duration minSwitchInterval;

  CallVideoQualityProfile get initialProfile => CallVideoQualityProfile.high;

  bool canSwitch(DateTime? lastSwitchAt, DateTime now) {
    if (lastSwitchAt == null) return true;
    return now.difference(lastSwitchAt) >= minSwitchInterval;
  }

  /// 依当前连接质量与滞后计数，给出应切换到的目标档位（逐档步进）；无需切换时返回 null。
  CallVideoQualityProfile? targetProfile({
    required ConnectionQuality connectionQuality,
    required CallVideoQualityProfile currentProfile,
    required int poorEvents,
    required int stableEvents,
  }) {
    switch (connectionQuality) {
      case ConnectionQuality.lost:
      case ConnectionQuality.poor:
        return poorEvents >= poorEventsBeforeDowngrade
            ? currentProfile._stepped(-1)
            : null;
      case ConnectionQuality.good:
      case ConnectionQuality.excellent:
        return stableEvents >= stableEventsBeforeUpgrade
            ? currentProfile._stepped(1)
            : null;
      case ConnectionQuality.unknown:
        return null;
    }
  }
}
