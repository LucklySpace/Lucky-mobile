import 'dart:async';

import 'package:get/get.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:livekit_noise_filter/livekit_noise_filter.dart';

import '../models/call_session.dart';
import 'livekit_media_quality_policy.dart';

/// LiveKit 媒体后端（唯一媒体实现；SRS/WHIP-WHEP 链路已移除）。
///
/// 职责分工：
/// - **房间与信令**走 im-live 的 `/live`（[CallSignalingService]）——加入房间后服务端
///   下发 `mediaSession`，里面带 LiveKit 的 serverUrl / room / token；
/// - **媒体**由 LiveKit SDK 自己接管（它内部有自己的信令通道），客户端不做手工 SDP 协商。
///
/// 所以这里只负责：拿着服务端签发的 token 连上 LiveKit 房间、发布本地音视频、把远端轨道暴露给 UI。
class LiveKitCallService extends GetxService {
  static LiveKitCallService get to => Get.find();

  Room? _room;
  EventsListener<RoomEvent>? _listener;
  final CallVideoQualityPolicy _qualityPolicy = const CallVideoQualityPolicy();

  /// Krisp AI 降噪(livekit_noise_filter,模型在设备本地推理,音频不出设备)。
  /// **默认常开、无 UI 开关**(对齐微信:降噪是通话的默认品质,不是用户要操心的选项)。
  /// 懒创建 + 失败降级:插件在个别机型/环境初始化失败时,通话回退到 WebRTC 内建 3A,不影响接通。
  LiveKitNoiseFilter? _noiseFilter;

  int _poorQualityEvents = 0;
  int _stableQualityEvents = 0;
  DateTime? _lastQualitySwitchAt;
  bool _switchingQuality = false;

  /// 本地视频轨道（用于本地预览）
  final Rxn<VideoTrack> localVideo = Rxn<VideoTrack>();

  /// 远端视频轨道：participant identity → track
  final RxMap<String, VideoTrack> remoteVideos = <String, VideoTrack>{}.obs;

  final RxBool connected = false.obs;
  final RxBool micEnabled = true.obs;
  final RxBool cameraEnabled = true.obs;
  final Rx<ConnectionQuality> connectionQuality = ConnectionQuality.unknown.obs;
  final Rx<CallVideoQualityProfile> videoQualityProfile =
      CallVideoQualityProfile.high.obs;

  @override
  void onClose() {
    unawaited(disconnect());
    super.onClose();
  }

  /// 音频采集选项:双层降噪。
  ///
  /// - **基线(始终生效)**: WebRTC 内建 3A —— 回声消除/噪声抑制/自动增益,并显式开启
  ///   高通滤波(滤除空调风扇类低频轰鸣,SDK 默认关)与键盘敲击检测。这是 LiveKit 官方
  ///   对自托管部署的推荐配置。
  /// - **增强(尽力而为)**: Krisp AI 降噪作为采集后处理器(TrackProcessor),对人声外的
  ///   背景噪声(街道/餐厅/键盘)有明显优于传统 NS 的抑制;插件初始化失败时自动只留基线。
  AudioCaptureOptions _audioCaptureOptions() {
    _noiseFilter ??= _tryCreateNoiseFilter();
    return AudioCaptureOptions(
      echoCancellation: true,
      noiseSuppression: true,
      autoGainControl: true,
      highPassFilter: true,
      typingNoiseDetection: true,
      voiceIsolation: true,
      processor: _noiseFilter,
    );
  }

  LiveKitNoiseFilter? _tryCreateNoiseFilter() {
    try {
      return LiveKitNoiseFilter();
    } catch (e) {
      Get.log('⚠️ AI 降噪初始化失败,回退 WebRTC 内建降噪: $e');
      return null;
    }
  }

  /// 连接 LiveKit 房间并发布本地音视频。
  ///
  /// [session] 来自 im-live 下发的 mediaSession（provider 必须是 livekit）。
  /// [enableCamera] 语音通话传 false：只发布麦克风，不开摄像头。
  Future<bool> connect(MediaSession session, {bool enableCamera = true}) async {
    final livekit = session.livekit;
    if (livekit == null || livekit.serverUrl.isEmpty || livekit.token.isEmpty) {
      Get.log('❌ LiveKit 连接参数不完整');
      return false;
    }

    // 幂等：重复 join 同一个房间时不要连第二次
    if (connected.value) return true;

    final room = Room(
      roomOptions: RoomOptions(
        adaptiveStream: true, // 按渲染尺寸自适应订阅分辨率，省流量
        dynacast: true, // 无人订阅的层自动停发
        defaultAudioCaptureOptions: _audioCaptureOptions(),
        defaultCameraCaptureOptions:
            _qualityPolicy.initialProfile.cameraCaptureOptions(),
        defaultVideoPublishOptions:
            _qualityPolicy.initialProfile.publishOptions,
      ),
    );
    _room = room;
    _bindEvents(room);

    try {
      await room.connect(livekit.serverUrl, livekit.token);

      // 连上之后再发布本地轨道——先 connect 再 publish 是 LiveKit 的要求
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (enableCamera) {
        await room.localParticipant?.setCameraEnabled(
          true,
          cameraCaptureOptions:
              _qualityPolicy.initialProfile.cameraCaptureOptions(),
        );
      }

      _refreshLocalVideo();
      connected.value = true;
      micEnabled.value = true;
      cameraEnabled.value = enableCamera;
      videoQualityProfile.value = _qualityPolicy.initialProfile;

      Get.log('✅ 已连接 LiveKit 房间: ${livekit.room}');
      return true;
    } catch (e) {
      Get.log('❌ 连接 LiveKit 失败: $e');
      await disconnect();
      return false;
    }
  }

  void _bindEvents(Room room) {
    final listener = room.createListener();
    _listener = listener;

    listener
      ..on<TrackSubscribedEvent>((event) {
        final track = event.track;
        if (track is VideoTrack) {
          remoteVideos[event.participant.identity] = track;
        }
      })
      ..on<TrackUnsubscribedEvent>((event) {
        if (event.track is VideoTrack) {
          remoteVideos.remove(event.participant.identity);
        }
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        remoteVideos.remove(event.participant.identity);
      })
      // 本地轨道发布/取消发布后要重新取一次本地预览轨道，
      // 否则关掉摄像头再打开，预览会一直停在旧轨道上（或空白）
      ..on<LocalTrackPublishedEvent>((_) => _refreshLocalVideo())
      ..on<LocalTrackUnpublishedEvent>((_) => _refreshLocalVideo())
      ..on<ParticipantConnectionQualityUpdatedEvent>((event) {
        if (event.participant.sid != room.localParticipant?.sid) return;
        connectionQuality.value = event.connectionQuality;
        unawaited(_adaptVideoQuality(event.connectionQuality));
      })
      ..on<RoomDisconnectedEvent>((_) {
        Get.log('🔌 LiveKit 房间已断开');
        _resetState();
      });
  }

  void _refreshLocalVideo() {
    final publication = _room?.localParticipant?.videoTrackPublications
        .where((p) => p.track != null)
        .firstOrNull;
    localVideo.value = publication?.track as VideoTrack?;
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    await _room?.localParticipant?.setMicrophoneEnabled(enabled);
    micEnabled.value = enabled;
  }

  Future<void> setCameraEnabled(bool enabled) async {
    final options = _cameraOptionsFor(videoQualityProfile.value);
    await _room?.localParticipant?.setCameraEnabled(
      enabled,
      cameraCaptureOptions: enabled ? options : null,
    );
    cameraEnabled.value = enabled;
    _refreshLocalVideo();
  }

  /// 前后摄像头切换
  Future<void> switchCamera() async {
    final track = localVideo.value;
    if (track is! LocalVideoTrack) return;

    final current = track.currentOptions;
    if (current is! CameraCaptureOptions) return;

    await track.setCameraPosition(
      current.cameraPosition == CameraPosition.front
          ? CameraPosition.back
          : CameraPosition.front,
    );
  }

  Future<void> _adaptVideoQuality(ConnectionQuality quality) async {
    if (!connected.value || !cameraEnabled.value) return;
    final track = localVideo.value;
    if (track is! LocalVideoTrack) return;

    switch (quality) {
      case ConnectionQuality.lost:
      case ConnectionQuality.poor:
        _poorQualityEvents++;
        _stableQualityEvents = 0;
        break;
      case ConnectionQuality.good:
      case ConnectionQuality.excellent:
        _stableQualityEvents++;
        _poorQualityEvents = 0;
        break;
      case ConnectionQuality.unknown:
        return;
    }

    final target = _qualityPolicy.targetProfile(
      connectionQuality: quality,
      currentProfile: videoQualityProfile.value,
      poorEvents: _poorQualityEvents,
      stableEvents: _stableQualityEvents,
    );
    if (target == null) return;
    if (!_qualityPolicy.canSwitch(_lastQualitySwitchAt, DateTime.now())) return;

    await _applyVideoQuality(target);
  }

  Future<void> _applyVideoQuality(CallVideoQualityProfile profile) async {
    if (_switchingQuality) return;
    final track = localVideo.value;
    if (track is! LocalVideoTrack) return;

    _switchingQuality = true;
    try {
      final options = _cameraOptionsFor(profile);
      await track.restartTrack(options);
      videoQualityProfile.value = profile;
      _lastQualitySwitchAt = DateTime.now();
      // 切换后重置计数：每一档升/降都需重新累计足够证据，避免一次抖动连跳多档
      _poorQualityEvents = 0;
      _stableQualityEvents = 0;
      Get.log('📹 LiveKit 视频画质切换到 ${profile.height}p');
    } catch (e) {
      Get.log('⚠️ LiveKit 视频画质切换失败: $e');
    } finally {
      _switchingQuality = false;
      _refreshLocalVideo();
    }
  }

  CameraCaptureOptions _cameraOptionsFor(CallVideoQualityProfile profile) {
    final track = localVideo.value;
    final current = track is LocalVideoTrack ? track.currentOptions : null;
    if (current is CameraCaptureOptions) {
      return profile.cameraCaptureOptions(
        cameraPosition: current.cameraPosition,
        deviceId: current.deviceId,
      );
    }
    return profile.cameraCaptureOptions();
  }

  Future<void> disconnect() async {
    await _listener?.dispose();
    _listener = null;

    final room = _room;
    _room = null;
    _resetState();

    if (room != null) {
      await room.disconnect();
      await room.dispose();
    }
  }

  void _resetState() {
    connected.value = false;
    localVideo.value = null;
    remoteVideos.clear();
    connectionQuality.value = ConnectionQuality.unknown;
    videoQualityProfile.value = _qualityPolicy.initialProfile;
    _poorQualityEvents = 0;
    _stableQualityEvents = 0;
    _lastQualitySwitchAt = null;
    _switchingQuality = false;
  }
}
