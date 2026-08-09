import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/chat/chat_video_controller.dart';
import '../../../models/call_session.dart';
import '../../../services/call_signaling_service.dart';
import '../../../services/livekit_call_service.dart';
import '../../../services/event_bus_service.dart';

/// 视频通话页面（媒体后端：LiveKit；SRS/WHIP-WHEP 链路已移除）。
///
/// 实现一对一视频通话：本地预览、远程视频显示、摄像头切换和音频控制。
/// 媒体协商由 LiveKit SDK 内部完成——join 后 im-live 下发 mediaSession（serverUrl + 本人 token），
/// 双方进房后 SDK 自动互相订阅轨道。
class VideoCallPage extends StatefulWidget {
  const VideoCallPage({Key? key}) : super(key: key);

  @override
  State<VideoCallPage> createState() => _VideoCallPageState();
}

class _VideoCallPageState extends State<VideoCallPage>
    with AutomaticKeepAliveClientMixin {
  /// 事件总线，用于处理通话相关的事件
  final EventBus _eventBus = Get.find<EventBus>();

  late final String _userId; // 当前用户ID
  late final String _friendId; // 对方用户的ID
  /// 进入页面时的媒体模式（决定权限申请与首发轨道）；通话中「切到语音」后的
  /// 实时模式以 [ChatVideoController.isVideoCall] 为准（权威帧驱动，布局响应式跟随）。
  late final bool _initialVideo;
  bool _isAudioEnabled = true; // 音频是否开启（LiveKit 连上后默认开麦）

  LiveKitCallService get _livekit => Get.find<LiveKitCallService>();

  ChatVideoController get _callController => Get.find<ChatController>().video;

  /// 通话是否已由对端结束（拒绝/取消/挂断/离线）。
  /// 置位后关闭页面时不再回发挂断/取消信令——对端已收尾，避免多余信令。
  bool _ended = false;

  /// 通话是否真的接通过：房间里出现过对端轨道。
  /// 挂断时据此决定发「挂断(706)」还是「取消(704)」——两者会落成不同的通话记录。
  bool get _hasConnectedPeer => _livekit.remoteVideos.isNotEmpty;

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
    _initialVideo = Get.arguments['isVideo'] as bool? ?? true;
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

  /// 等待 im-live 在 join 后下发媒体会话（serverUrl/token 全由服务端给）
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
      // 请求权限：语音通话只要麦克风，不打扰用户要相机权限
      final micStatus = await Permission.microphone.request();
      final cameraGranted =
          !_initialVideo || (await Permission.camera.request()).isGranted;

      if (!micStatus.isGranted || !cameraGranted) {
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

      // LiveKit 的媒体协商由 SDK 内部完成，客户端只需拿服务端签发的 token 连房间。
      // 双方都进房后 SDK 会自动互相订阅轨道。语音通话不发布摄像头轨道。
      final ok = await _livekit.connect(session, enableCamera: _initialVideo);
      if (!ok) {
        Get.snackbar('error'.tr, 'call.media_connect_failed'.tr,
            backgroundColor: AppColors.themed.cardSurface,
            duration: const Duration(seconds: 2));
        Get.back();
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
      // 释放媒体资源（LiveKit 由 SDK 管）
      await _livekit.disconnect();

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
    _eventBus.off('call_reject');
    _eventBus.off('call_cancel');
    _eventBus.off('call_hangup');

    // 关闭屏幕常亮
    WakelockPlus.disable();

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
              _buildCallPhaseOverlay(), // 接通前状态文案（呼叫中/对方振铃中/接通中）
              _buildControlButtons(), // 控制按钮
            ],
          ),
        ),
      ),
    );
  }

  /// 构建本地视频预览窗口（LiveKit 轨道渲染；语音模式显示占位，含通话中降级）
  Widget _buildLocalVideoPreview() {
    return Obx(() {
      if (!_callController.isVideoCall.value) {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.phone_in_talk,
                  color: AppColors.textWhite, size: AppSizes.iconLarge * 2),
              const SizedBox(height: AppSizes.spacing16),
              Text('call.voice_mode'.tr,
                  style: const TextStyle(color: AppColors.textWhite)),
            ],
          ),
        );
      }
      final track = _livekit.localVideo.value;
      if (track == null) return _buildLoadingIndicator();
      return lk.VideoTrackRenderer(
        track,
        fit: lk.VideoViewFit.cover,
        mirrorMode: lk.VideoViewMirrorMode.mirror,
      );
    });
  }

  /// 接通前的阶段文案（对齐主流 IM）：呼叫中 → 对方振铃中 → 接通中；接通后隐藏。
  Widget _buildCallPhaseOverlay() {
    return Positioned(
      top: AppSizes.spacing80,
      left: 0,
      right: 0,
      child: Obx(() {
        final status = _callController.callStatus.value;
        final String text;
        if (status == CallStatus.outgoing) {
          text = _callController.peerRinging.value
              ? 'call.ringing_peer'.tr
              : 'call.calling'.tr;
        } else if (status == CallStatus.connecting) {
          text = 'call.connecting'.tr;
        } else {
          return const SizedBox.shrink();
        }
        return Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: AppColors.textWhite, fontSize: AppSizes.font14),
        );
      }),
    );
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

  /// 构建远程视频窗口（右上角小窗；语音模式无远端画面，不占位）
  Widget _buildRemoteVideoWindow() {
    return Obx(() => _callController.isVideoCall.value
        ? _buildRemoteVideoWindowBody()
        : const SizedBox.shrink());
  }

  Widget _buildRemoteVideoWindowBody() {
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
    return Obx(() {
      // 1:1 通话房间里除了自己只会有一个人
      final track = _livekit.remoteVideos.values.firstOrNull;
      if (track == null) return _buildWaitingPeer();
      return lk.VideoTrackRenderer(track, fit: lk.VideoViewFit.cover);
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
        child: Obx(() {
          final isVideo = _callController.isVideoCall.value;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (isVideo)
                _buildControlButton(
                  icon: Icons.switch_camera,
                  onPressed: _handleCameraSwitch,
                ),
              // 切到语音（对齐微信）：双方由权威帧同步降级，仅视频模式可见
              if (isVideo)
                _buildControlButton(
                  icon: Icons.phone,
                  onPressed: () => _callController.switchToVoice(),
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
          );
        }),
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
    await _livekit.switchCamera();
  }

  /// 处理音频开关事件
  Future<void> _handleAudioToggle() async {
    final next = !_livekit.micEnabled.value;
    await _livekit.setMicrophoneEnabled(next);
    setState(() => _isAudioEnabled = next);
  }
}
