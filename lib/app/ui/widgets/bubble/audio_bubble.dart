import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../models/message_receive.dart';
import '../../../controller/chat_controller.dart';
import 'bubble_frame.dart';

/// 语音消息气泡，messageContentType=120。
///
/// 仿微信：气泡内为「声波弧形图标 + 时长」，点击整条播放。
/// 声波方向随收发镜像——对方(左)弧口朝右 `)))`，自己(右)镜像成 `(((`；播放时弧形逐段跳动。
///
/// 之前没有对应气泡，语音消息会 fallback 成文本气泡（读 TextMessageBody.text → null）→ 显示空白。
class AudioBubble extends StatefulWidget {
  const AudioBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.name,
    required this.avatar,
  });

  final IMessage message;
  final bool isMe;
  final String name;
  final String avatar;

  @override
  State<AudioBubble> createState() => _AudioBubbleState();
}

class _AudioBubbleState extends State<AudioBubble>
    with SingleTickerProviderStateMixin {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;

  // 播放时驱动声波弧「逐段跳动」的循环动画
  late final AnimationController _waveController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) _stopUi();
    });
  }

  @override
  void dispose() {
    _waveController.dispose();
    _player.dispose();
    super.dispose();
  }

  void _stopUi() {
    _waveController.stop();
    _waveController.reset();
    setState(() => _playing = false);
  }

  Future<void> _toggle(String url) async {
    if (url.isEmpty) return;

    if (_playing) {
      await _player.stop();
      if (mounted) _stopUi();
      return;
    }

    await _player.play(UrlSource(url));
    if (mounted) {
      _waveController.repeat();
      setState(() => _playing = true);
      _markReadOnPlay();
    }
  }

  /// 播放收到的语音后标记已读并持久化（红点随之消失）。
  ///
  /// 严格只对**别人发的、当前未读**的语音生效——自己发的语音不参与，避免误标。
  void _markReadOnPlay() {
    if (widget.isMe) return;
    final body = AudioMessageBody.fromMessageBody(widget.message.messageBody);
    if (body == null || (body.isRead ?? false)) return;
    if (widget.message.messageId.isEmpty) return;

    final updated =
        widget.message.copyWith(messageBody: body.copyWith(isRead: true));
    // 更新内存列表 + 落库：下次进会话重新加载也保持已读
    Get.find<ChatController>().message.patchMessage(updated);
  }

  @override
  Widget build(BuildContext context) {
    final body = AudioMessageBody.fromMessageBody(widget.message.messageBody);
    final url = AppConfig.getFullUrl(body?.path);
    final duration = body?.duration ?? 0;
    final colors = AppColors.themed;
    final isMe = widget.isMe;

    // 尾部占位宽度：气泡随时长变长（对齐微信），封顶避免撑满屏幕。
    // 不再用固定 width——短时长时固定宽容不下内容会导致 Row 溢出；改成内容自适应 + 尾部留白。
    final tailWidth = (duration * 4).clamp(0, 96).toDouble();
    final contentColor = isMe ? AppColors.primary : colors.textSecondary;

    // 未读红点：仅「别人发的 + 未读」显示；isRead 为 null 视作未读；自己发的永不显示
    final showUnreadDot = !isMe && !(body?.isRead ?? false);

    // 声波弧图标（对方朝右、自己镜像朝左）
    final waveIcon = Transform.flip(
      flipX: isMe,
      child: AnimatedBuilder(
        animation: _waveController,
        builder: (context, _) => CustomPaint(
          size: const Size(20, 18),
          painter: _SoundWavePainter(
            color: contentColor,
            playing: _playing,
            progress: _waveController.value,
          ),
        ),
      ),
    );

    final durationText = Text(
      "$duration''",
      style: TextStyle(
        // 与文本气泡完全对齐：同字号 font16 + 同行高倍数 1.25，
        // 使行高 = 16×1.25 = 20，配合上下 spacing8 padding → 气泡高度与单行文本气泡一致（36）。
        // 声波图标 18px < 20，不会撑高。
        fontSize: AppSizes.font16,
        height: 1.25,
        fontWeight: FontWeight.w500,
        color: contentColor,
      ),
    );

    // 收发镜像布局：对方 [声波 时长 尾留白]，自己 [尾留白 时长 声波]，
    // 内容始终贴发送方一侧，尾部留白随时长增长。
    final tail = SizedBox(width: tailWidth);
    final rowChildren = isMe
        ? [
            tail,
            durationText,
            const SizedBox(width: AppSizes.spacing8),
            waveIcon
          ]
        : [
            waveIcon,
            const SizedBox(width: AppSizes.spacing8),
            durationText,
            tail
          ];

    final Widget bubble = GestureDetector(
      onTap: () => _toggle(url),
      behavior: HitTestBehavior.opaque,
      child: Container(
        // 竖向 padding 与文本气泡一致（spacing8），配合下方 font16 的时长文字，
        // 使语音气泡与单行文本气泡等高。宽度由内容自适应（不固定宽，避免短时长溢出）。
        padding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing12,
          vertical: AppSizes.spacing8,
        ),
        // 与文本气泡同款：me 主色淡底、other 卡片底；四角统一圆角，与图片/视频气泡一致
        decoration: BoxDecoration(
          color: isMe
              ? AppColors.primary.withValues(alpha: 0.2)
              : colors.cardSurface,
          borderRadius: BorderRadius.circular(AppSizes.radius12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: rowChildren,
        ),
      ),
    );

    // 未读红点挂在气泡右侧（收到的语音才有），不侵入公共 BubbleFrame
    final Widget content = showUnreadDot
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              bubble,
              const SizedBox(width: AppSizes.spacing6),
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: AppColors.error,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          )
        : bubble;

    return BubbleFrame(
      isMe: isMe,
      name: widget.name,
      avatar: widget.avatar,
      senderId: widget.message.fromId,
      messageTime: widget.message.messageTime,
      sendStatus: widget.message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(widget.message),
      child: content,
    );
  }
}

/// 微信/lucky-client 式声波：**正好三段**朝右张开的同心弧线（`)))`），无额外圆点。
///
/// 对齐 client 的三个 span（直径 6/12/18、只显示右边框）：三弧共用最左侧的发声原点，
/// 内小外大。播放时按 [progress] 让弧线 1→2→3 逐段点亮循环；静止时三段全亮。
/// 镜像由外层 [Transform.flip] 处理。
class _SoundWavePainter extends CustomPainter {
  _SoundWavePainter({
    required this.color,
    required this.playing,
    required this.progress,
  });

  final Color color;
  final bool playing;
  final double progress;

  // 三段弧的半径（内小外大，比例 1:2:3，对齐 client 的 6/12/18）
  static const List<double> _radii = [3, 6, 9];
  static const double _leftPad = 1.5; // 各弧左边缘对齐处
  static const double _startAngle = -0.7854; // -45°
  static const double _sweepAngle = 1.5708; // 90°，右侧张开成 )

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;

    // 播放时点亮的弧段数在 1~3 之间循环，静止时三段全亮
    final activeArcs = playing ? (progress * 3).floor() + 1 : 3;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;

    // 对齐 client：三个圆左边缘都贴在 _leftPad 处（圆心 x = _leftPad + r），
    // 只画右侧 90° 弧，形成由内到外的三段 ) ) )
    for (int i = 0; i < _radii.length; i++) {
      paint.color = i < activeArcs ? color : color.withValues(alpha: 0.25);
      final r = _radii[i];
      canvas.drawArc(
        Rect.fromCircle(center: Offset(_leftPad + r, cy), radius: r),
        _startAngle,
        _sweepAngle,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SoundWavePainter old) =>
      old.color != color || old.playing != playing || old.progress != progress;
}
