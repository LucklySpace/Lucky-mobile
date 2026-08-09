import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';

/// 「按住说话」录音按钮。
///
/// 此前项目里**没有任何录音入口**——能收能播别人的语音，自己却发不了。
///
/// 交互对齐主流 IM：
/// - 按住开始录音，松手发送；
/// - 上滑超过阈值取消（松手时取消，不发送）；
/// - 时长不足 1 秒视为误触，直接丢弃；
/// - 达到 60 秒上限自动结束并发送。
class VoiceRecorderButton extends StatefulWidget {
  const VoiceRecorderButton({
    super.key,
    required this.onRecorded,
    this.height = AppSizes.spacing36,
  });

  /// 录制完成：交出音频文件与时长（秒）
  final Future<void> Function(File file, int durationSec) onRecorded;

  final double height;

  /// 上滑取消的位移阈值（像素）
  static const double cancelDragDistance = 60;

  /// 最短有效时长；低于此值按误触丢弃
  static const int minDurationSec = 1;

  /// 最长录音时长
  static const int maxDurationSec = 60;

  @override
  State<VoiceRecorderButton> createState() => _VoiceRecorderButtonState();
}

class _VoiceRecorderButtonState extends State<VoiceRecorderButton> {
  final AudioRecorder _recorder = AudioRecorder();

  Timer? _ticker;
  bool _recording = false;
  bool _willCancel = false;
  int _elapsed = 0;
  double _dragStartY = 0;
  String? _path;

  @override
  void dispose() {
    _ticker?.cancel();
    // 组件被销毁时若还在录音，必须停掉，否则麦克风会一直被占着
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start(DragStartDetails details) async {
    if (_recording) return;

    if (!await _recorder.hasPermission()) {
      Get.snackbar('call.permission_title'.tr, 'voice.mic_required'.tr);
      return;
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

    // 语音优化参数（向主流 IM 看齐）：AAC-LC 单声道、16kHz、约 32kbps。
    // 语音是人声不是音乐，默认的 44.1kHz 立体声 128kbps 对语音是浪费——
    // 单声道窄带已足够清晰，体积约为默认的 1/6，弱网上传更快、服务端存储更省。
    // 容器仍是 m4a(MP4/AAC)，两端(iOS/Android)均原生可录可播；服务端已按音频场景
    // 把 MP4 容器归一化为 audio/mp4（否则 Android 的 isom/mp42 会被判成 video/mp4 而拒收）。
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 32000,
      ),
      path: path,
    );

    _dragStartY = details.globalPosition.dy;
    _path = path;
    _elapsed = 0;

    setState(() {
      _recording = true;
      _willCancel = false;
    });

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed++);
      if (_elapsed >= VoiceRecorderButton.maxDurationSec) {
        _stop(cancelled: false);
      }
    });
  }

  void _update(DragUpdateDetails details) {
    if (!_recording) return;
    final dragged = _dragStartY - details.globalPosition.dy;
    final willCancel = dragged > VoiceRecorderButton.cancelDragDistance;
    if (willCancel != _willCancel) {
      setState(() => _willCancel = willCancel);
    }
  }

  Future<void> _stop({required bool cancelled}) async {
    if (!_recording) return;

    _ticker?.cancel();
    _ticker = null;

    final duration = _elapsed;
    final path = await _recorder.stop();

    if (mounted) {
      setState(() {
        _recording = false;
        _willCancel = false;
        _elapsed = 0;
      });
    }

    final resolved = path ?? _path;
    _path = null;
    if (resolved == null) return;

    final file = File(resolved);

    // 取消 / 误触：删掉临时文件，不发送
    if (cancelled || duration < VoiceRecorderButton.minDurationSec) {
      if (!cancelled) {
        Get.snackbar('info'.tr, 'voice.too_short'.tr);
      }
      if (await file.exists()) {
        await file.delete();
      }
      return;
    }

    await widget.onRecorded(file, duration);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;

    return GestureDetector(
      onVerticalDragStart: _start,
      onVerticalDragUpdate: _update,
      onVerticalDragEnd: (_) => _stop(cancelled: _willCancel),
      onVerticalDragCancel: () => _stop(cancelled: true),
      child: Container(
        height: widget.height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _recording
              ? AppColors.primary.withValues(alpha: 0.15)
              : colors.pageBackground,
          borderRadius: BorderRadius.circular(AppSizes.radius6),
          border: Border.all(color: colors.divider),
        ),
        child: Text(
          _label(),
          style: TextStyle(
            fontSize: AppSizes.font14,
            color: _willCancel ? AppColors.error : colors.textPrimary,
          ),
        ),
      ),
    );
  }

  String _label() {
    if (!_recording) return 'voice.hold_to_talk'.tr;
    if (_willCancel) return 'voice.release_cancel'.tr;
    return 'voice.release_send'.trParams({'seconds': '$_elapsed'});
  }
}
