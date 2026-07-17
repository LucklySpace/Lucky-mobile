import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;
import 'package:get/get.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/call_session.dart';
import '../../../services/call_signaling_service.dart';
import '../../../services/livekit_call_service.dart';
import '../../../controller/webrtc_controller.dart';
import '../../../services/event_bus_service.dart';

/// 视频通话页面
/// 实现了一对一视频通话功能，包括本地预览、远程视频显示、摄像头切换和音频控制等功能
///
/// 参考资料:
/// - WebRTC实现: https://github.com/as946640/flutter_webrtc_demo/blob/main/README.md
/// - 全屏方案: https://dev59.com/_bTma4cB1Zd3GeqP-a-c
/// - 屏幕常亮: https://juejin.cn/post/7226745855033540666
class VideoCallPage extends StatefulWidget {
  const VideoCallPage({Key? key}) : super(key: key);

  @override
  State<VideoCallPage> createState() => _VideoCallPageState();
}

class _VideoCallPageState extends State<VideoCallPage>
    with AutomaticKeepAliveClientMixin {
  /// WebRTC 控制器，负责管理视频通话的核心功能
  final WebRtcController controller = Get.put(WebRtcController());

  /// 事件总线，用于处理通话相关的事件
  final EventBus _eventBus = Get.find<EventBus>();

  late final String _userId; // 当前用户的推流ID
  late final String _friendId; // 对方用户的ID
  late final bool _isInitiator; // 是否为通话发起方
  bool _isAudioEnabled = true; // 音频是否开启（LiveKit 连上后默认开麦）

  /// 当前是否走 LiveKit 媒体后端（由服务端下发的 mediaSession.provider 决定）
  bool _useLiveKit = false;

  LiveKitCallService get _livekit => Get.find<LiveKitCallService>();
  bool _isRemoteSuccess = false; // SRS 路径：远程流是否拉起来了

  /// 通话是否已由对端结束（拒绝/取消/挂断/离线）。
  /// 置位后关闭页面时不再回发挂断/取消信令——对端已收尾，避免多余信令。
  bool _ended = false;

  /// 通话是否真的接通过。
  ///
  /// 挂断时据此决定发「挂断(706)」还是「取消(704)」——两者会落成不同的通话记录。
  /// LiveKit 路径下没有手工拉流的概念，得看房间里有没有出现过对端轨道，
  /// 否则已接通的通话会被错记成「已取消」。
  bool get _hasConnectedPeer =>
      _useLiveKit ? _livekit.remoteVideos.isNotEmpty : _isRemoteSuccess;
  int cameraIndex = 0; // 相机索引

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _initializeParameters(); // 初始化参数
    _setupEventListeners(); // 设置事件监听
    _initVideo(); // 初始化视频
    _configureSystemUI(); // 配置系统UI
    WakelockPlus.enable(); // 保持屏幕常亮
  }

  /// 初始化从路由参数中获取的通话参数
  void _initializeParameters() {
    _userId = Get.arguments['userId'] as String? ?? '';
    _friendId = Get.arguments['friendId'] as String? ?? '';
    _isInitiator = Get.arguments['isInitiator'] as bool? ?? false;
  }

  /// 配置系统UI，设置状态栏透明和显示模式
  void _configureSystemUI() {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ));
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
      overlays: [SystemUiOverlay.top],
    );
  }

  void _setupEventListeners() {
    _eventBus.on('call_accept', (data) async {
      // LiveKit 下双方进房后 SDK 自动互相订阅轨道，不需要手工拉流
      if (_useLiveKit) return;

      // SRS 是手工推拉流：主叫必须等被叫接听（对端开始推流）后才能拉，否则必失败
      Get.log('对方已接听，开始拉流');
      final srs = Get.find<CallSignalingService>().mediaSession.value?.srs;
      if (srs == null) {
        Get.log('⚠️ 尚未拿到媒体会话，跳过拉流');
        return;
      }
      await _startRemoteStream(srs);
    });

    _eventBus.on('call_reject', (data) {
      _handleCallTermination('call.rejected'.tr);
    });

    _eventBus.on('call_cancel', (data) {
      _handleCallTermination('call.canceled'.tr);
    });

    _eventBus.on('call_hangup', (data) {
      _handleCallTermination('call.ended'.tr);
    });
  }

  void _handleCallTermination(String message) {
    if (_ended) return; // 幂等：多个结束事件只关闭一次
    _ended = true;
    Get.snackbar('info'.tr, message,
        backgroundColor: AppColors.themed.cardSurface,
        duration: const Duration(seconds: 2));
    // 对端已结束通话 → 关闭通话页（释放媒体走 PopScope，_ended 会跳过回发信令）
    if (mounted) Get.back();
  }

  Future<void> _startRemoteStream(SrsConnection srs) async {
    try {
      final remoteSuccess = await controller.addRemoteLive(
        srs,
        _friendId,
        callback: (bool res) {
          if (!res) {
            Get.snackbar('info'.tr, 'call.remote_video_failed'.tr,
                backgroundColor: AppColors.themed.cardSurface,
                duration: const Duration(seconds: 2));
          }
        },
      );

      if (!remoteSuccess) {
        Get.log('远程视频连接失败');
      }
      _isRemoteSuccess = remoteSuccess;
    } catch (e) {
      Get.log('启动远程视频流失败: $e');
    }
  }

  /// 等待 im-live 在 join 后下发媒体会话（端点/流名/ICE 全由服务端给）
  Future<MediaSession?> _awaitMediaSession() async {
    final signaling = Get.find<CallSignalingService>();
    final existing = signaling.mediaSession.value;
    if (existing != null) return existing;

    try {
      return await signaling.signals
          .firstWhere((s) => s.mediaSession != null)
          .timeout(const Duration(seconds: 10))
          .then((s) => s.mediaSession);
    } catch (e) {
      Get.log('❌ 等待媒体会话超时: $e');
      return null;
    }
  }

  Future<void> _initVideo() async {
    try {
      // 请求相机和麦克风权限
      final cameraStatus = await Permission.camera.request();
      final micStatus = await Permission.microphone.request();

      if (!cameraStatus.isGranted || !micStatus.isGranted) {
        Get.snackbar('call.permission_title'.tr, 'call.permission_required'.tr,
            backgroundColor: AppColors.themed.cardSurface,
            duration: const Duration(seconds: 2));
        Get.back();
        return;
      }

      final session = await _awaitMediaSession();
      if (session == null) {
        Get.snackbar('error'.tr, 'call.media_unavailable'.tr,
            backgroundColor: AppColors.themed.cardSurface,
            duration: const Duration(seconds: 2));
        Get.back();
        return;
      }

      // 后端可配 livekit / srs 两种媒体后端，客户端按下发的 provider 选实现。
      // 生产默认是 livekit。
      _useLiveKit = session.isLiveKit;

      if (_useLiveKit) {
        // LiveKit 的媒体协商由 SDK 内部完成，客户端只需拿服务端签发的 token 连房间。
        // 双方都进房后 SDK 会自动互相订阅轨道，不需要「主叫等被叫接听后再拉流」那一套。
        final ok = await _livekit.connect(session);
        if (!ok) {
          Get.snackbar('error'.tr, 'call.media_connect_failed'.tr,
              backgroundColor: AppColors.themed.cardSurface,
              duration: const Duration(seconds: 2));
          Get.back();
        }
        return;
      }

      final srs = session.srs;
      if (srs == null) {
        Get.snackbar('error'.tr, 'call.media_session_incomplete'.tr,
            backgroundColor: AppColors.themed.cardSurface,
            duration: const Duration(seconds: 2));
        Get.back();
        return;
      }

      await controller.loadDevices();
      await controller.openVideo(iceServers: srs.iceServers);

      final localSuccess = await controller.addLocalMedia(
        srs,
        _userId,
        callback: (bool res) {
          if (!res) {
            Get.snackbar('info'.tr, 'call.local_video_failed'.tr,
                backgroundColor: AppColors.themed.cardSurface,
                duration: const Duration(seconds: 2));
          }
        },
      );

      if (!localSuccess) return;

      // SRS 是手工推拉流：被叫方进来时主叫已在推流，可以直接拉；
      // 主叫方则要等被叫接听（call_accept）后再拉，否则对端还没开始推。
      if (!_isInitiator) {
        await _startRemoteStream(srs);
      }
    } catch (e) {
      Get.log('初始化视频失败: $e');
      Get.snackbar('error'.tr, 'call.init_failed'.tr,
          backgroundColor: AppColors.themed.cardSurface,
          duration: const Duration(seconds: 2));
    }
  }

  Future<void> _closeVideo() async {
    try {
      // 关闭媒体资源：两套后端各自释放（LiveKit 由 SDK 管，SRS 是我们手工建的 PeerConnection）
      if (_useLiveKit) {
        await _livekit.disconnect();
      } else {
        await controller.close();
      }

      // 恢复系统 UI 设置
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
      await SystemChrome.setPreferredOrientations(
          [DeviceOrientation.portraitUp]);

      // 本方主动挂断才发信令给对方：接通过 → 挂断(706)，未接通 → 取消(704)。
      // 若通话已由对端结束（_ended），对端已收尾，不再回发多余信令。
      if (!_ended && _userId.isNotEmpty && _friendId.isNotEmpty) {
        try {
          final video = Get.find<ChatController>().video;
          if (_hasConnectedPeer) {
            await video.hangupCall(_friendId);
          } else {
            await video.cancelCall(_friendId);
          }
        } catch (e) {
          Get.log('发送挂断消息时出错: $e');
        }
      }
    } catch (e) {
      Get.log('关闭视频时出错: $e');
    } finally {
      // 确保返回上一页
      Get.back();
    }
  }

  @override
  void dispose() {
    // 移除事件监听
    _eventBus.off('call_accept');
    _eventBus.off('call_reject');
    _eventBus.off('call_cancel');
    _eventBus.off('call_hangup');

    // 关闭屏幕常亮
    WakelockPlus.disable();

    // 删除控制器实例
    Get.delete<WebRtcController>();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // WillPopScope 已废弃，改用 PopScope：返回时先释放媒体资源再放行。
    // canPop:false + onPopInvoked 里手动 pop，保证 _closeVideo 一定先跑完。
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // 先把 NavigatorState 抓住，再 await——await 之后 context 可能已失效
        final navigator = Navigator.of(context);
        await _closeVideo();
        navigator.pop();
      },
      child: Scaffold(
        backgroundColor: AppColors.black,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildLocalVideoPreview(), // 本地视频预览
              _buildRemoteVideoWindow(), // 远程视频窗口
              _buildControlButtons(), // 控制按钮
            ],
          ),
        ),
      ),
    );
  }

  /// 构建本地视频预览窗口
  ///
  /// 两套媒体后端的渲染方式不同，必须按 provider 分流：
  /// - LiveKit：SDK 自己管理轨道，用它的 [lk.VideoTrackRenderer]；
  /// - SRS：我们手工做 SDP 协商，渲染的是 [RTCVideoRenderer]。
  Widget _buildLocalVideoPreview() {
    if (_useLiveKit) {
      return Obx(() {
        final track = _livekit.localVideo.value;
        if (track == null) return _buildLoadingIndicator();
        return lk.VideoTrackRenderer(
          track,
          fit: lk.VideoViewFit.cover,
          mirrorMode: lk.VideoViewMirrorMode.mirror,
        );
      });
    }

    return Obx(() {
      if (controller.rtcList.isEmpty) {
        return _buildLoadingIndicator();
      }
      final localRenderer =
          controller.rtcList[0]['renderer'] as RTCVideoRenderer;
      return RTCVideoView(
        localRenderer,
        mirror: true, // 镜像显示本地视频
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      );
    });
  }

  /// 构建加载指示器
  Widget _buildLoadingIndicator() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(color: AppColors.textWhite),
          const SizedBox(height: AppSizes.spacing16),
          Text('call.starting_camera'.tr,
              style: const TextStyle(color: AppColors.textWhite)),
        ],
      ),
    );
  }

  /// 构建远程视频窗口（右上角小窗）
  Widget _buildRemoteVideoWindow() {
    return Positioned(
      top: AppSizes.spacing40,
      right: AppSizes.spacing20,
      child: Container(
        width: AppSizes.spacing120,
        height: AppSizes.spacing160,
        decoration: BoxDecoration(
          color: AppColors.mask,
          borderRadius: BorderRadius.circular(AppSizes.radius8),
          border: Border.all(color: AppColors.textWhite.withValues(alpha: 0.3)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSizes.radius8),
          child: _buildRemoteVideoPreview(),
        ),
      ),
    );
  }

  /// 构建远程视频预览
  Widget _buildRemoteVideoPreview() {
    if (_useLiveKit) {
      return Obx(() {
        // 1:1 通话房间里除了自己只会有一个人
        final track = _livekit.remoteVideos.values.firstOrNull;
        if (track == null) return _buildWaitingPeer();
        return lk.VideoTrackRenderer(track, fit: lk.VideoViewFit.cover);
      });
    }

    return Obx(() {
      if (controller.rtcList.length < 2) {
        return _buildWaitingPeer();
      }
      final remoteRenderer =
          controller.rtcList[1]['renderer'] as RTCVideoRenderer;
      return RTCVideoView(
        remoteRenderer,
        mirror: false,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      );
    });
  }

  Widget _buildWaitingPeer() {
    return Center(
      child: Text(
        'call.waiting_connect'.tr,
        style: const TextStyle(
            color: AppColors.textWhite, fontSize: AppSizes.font12),
      ),
    );
  }

  /// 构建底部控制按钮
  Widget _buildControlButtons() {
    return Positioned(
      bottom: AppSizes.spacing50,
      left: 0,
      right: 0,
      child: Container(
        height: AppSizes.spacing80,
        padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildControlButton(
              icon: Icons.switch_camera,
              onPressed: _handleCameraSwitch,
            ),
            _buildControlButton(
              icon: Icons.call_end,
              backgroundColor: AppColors.error,
              iconColor: AppColors.textWhite,
              size: AppSizes.radius35,
              iconSize: AppSizes.iconLarge,
              onPressed: _closeVideo,
            ),
            _buildControlButton(
              icon: _isAudioEnabled ? Icons.mic : Icons.mic_off,
              onPressed: _handleAudioToggle,
            ),
          ],
        ),
      ),
    );
  }

  /// 构建圆形控制按钮
  Widget _buildControlButton({
    required IconData icon,
    required VoidCallback onPressed,
    Color backgroundColor = const Color(0x8AFFFFFF), // Colors.white54
    Color iconColor = AppColors.black, // Colors.black
    double size = AppSizes.radius30,
    double iconSize = AppSizes.iconMedium,
  }) {
    return CircleAvatar(
      radius: size,
      backgroundColor: backgroundColor,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(
          icon,
          color: iconColor,
          size: iconSize,
        ),
      ),
    );
  }

  /// 处理摄像头切换事件
  Future<void> _handleCameraSwitch() async {
    if (_useLiveKit) {
      await _livekit.switchCamera();
      return;
    }

    final currentId = controller.cameraIndex;
    final isFront = currentId?.contains('1') ?? true;
    final newDeviceId = controller.getVideoDevice(front: !isFront);
    await controller.selectVideoInput(newDeviceId);
  }

  /// 处理音频开关事件
  Future<void> _handleAudioToggle() async {
    if (_useLiveKit) {
      final next = !_livekit.micEnabled.value;
      await _livekit.setMicrophoneEnabled(next);
      setState(() => _isAudioEnabled = next);
      return;
    }

    await controller.toggleAudio();
    setState(() {
      _isAudioEnabled = !_isAudioEnabled;
    });
  }
}
