import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../utils/slider_captcha.dart';

/// 滑动验证码控件（发送短信验证码的前置人机校验）。
///
/// 拖动过程中按 [SliderCaptchaTrack] 的规则采样轨迹，滑到最右端后回调 [onSolved]，
/// 由调用方拿 challenge 的 token 签名并发起短信请求。
///
/// 滑轨可用行程受 [minTrackWidth] 兜底：后端要求实际滑动距离不小于
/// [SliderCaptchaTrack.minDistance]（默认 120px），行程不够则永远验不过。
class SliderCaptcha extends StatefulWidget {
  const SliderCaptcha({
    super.key,
    required this.onSolved,
    this.hintText,
    this.verifyingText,
    this.busy = false,
  });

  /// 滑动完成回调：入参为本次滑动的距离、耗时与轨迹串
  final Future<void> Function(int distance, int durationMs, String track)
      onSolved;

  /// 为空时取 i18n 默认文案（const 构造器无法直接用 `.tr`）
  final String? hintText;
  final String? verifyingText;

  /// 外部是否正在处理（如正在请求短信），期间禁止再次拖动
  final bool busy;

  /// 滑块尺寸
  static const double handleSize = 44;

  /// 滑轨最小宽度：handle + 后端要求的最小滑动距离，再留一点余量
  static const double minTrackWidth =
      handleSize + SliderCaptchaTrack.minDistance + 16;

  @override
  State<SliderCaptcha> createState() => _SliderCaptchaState();
}

class _SliderCaptchaState extends State<SliderCaptcha> {
  final SliderCaptchaTrack _track = SliderCaptchaTrack();

  double _progress = 0;
  double _maxOffset = 0;
  bool _dragging = false;
  bool _passed = false;
  int _startedAtMs = 0;
  double _startDy = 0;

  int get _elapsedMs => _startedAtMs == 0
      ? 0
      : DateTime.now().millisecondsSinceEpoch - _startedAtMs;

  bool get _locked => widget.busy || _passed;

  void _reset() {
    _track.clear();
    setState(() {
      _progress = 0;
      _dragging = false;
      _passed = false;
      _startedAtMs = 0;
      _startDy = 0;
    });
  }

  void _onDragStart(DragStartDetails details) {
    if (_locked) return;
    _track.clear();
    _startedAtMs = DateTime.now().millisecondsSinceEpoch;
    _startDy = details.localPosition.dy;
    setState(() {
      _dragging = true;
      _progress = 0;
    });
    _track.sample(x: 0, y: 0, t: 0);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _locked) return;
    final next = (_progress + details.delta.dx).clamp(0.0, _maxOffset);
    setState(() => _progress = next);
    _track.sample(
      x: next.round(),
      y: (details.localPosition.dy - _startDy).round(),
      t: _elapsedMs,
    );
  }

  Future<void> _onDragEnd(DragEndDetails _) async {
    if (!_dragging || _locked) return;
    setState(() => _dragging = false);

    // 未滑到底：直接复位重来（后端按最终位移校验，滑不到底没有提交的意义）
    if (_progress < _maxOffset - 4) {
      _reset();
      return;
    }

    final distance = _maxOffset.round();
    final durationMs = _elapsedMs;
    _track.sample(x: distance, y: 0, t: durationMs);

    setState(() {
      _progress = _maxOffset;
      _passed = true;
    });

    final trackStr = _track.encode(distance: distance, durationMs: durationMs);
    try {
      await widget.onSolved(distance, durationMs, trackStr);
    } finally {
      if (mounted) _reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : SliderCaptcha.minTrackWidth;
        _maxOffset =
            (trackWidth - SliderCaptcha.handleSize).clamp(0.0, trackWidth);

        return Container(
          height: SliderCaptcha.handleSize,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(SliderCaptcha.handleSize / 2),
          ),
          child: Stack(
            children: [
              // 已滑过的进度条
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Container(
                  width: _progress + SliderCaptcha.handleSize / 2,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.18),
                    borderRadius:
                        BorderRadius.circular(SliderCaptcha.handleSize / 2),
                  ),
                ),
              ),
              Center(
                child: Text(
                  widget.busy
                      ? (widget.verifyingText ?? 'captcha.verifying'.tr)
                      : (widget.hintText ?? 'captcha.drag_hint'.tr),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              // 滑块
              Positioned(
                left: _progress,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: _onDragEnd,
                  child: Container(
                    width: SliderCaptcha.handleSize,
                    decoration: BoxDecoration(
                      color: _passed
                          ? AppColors.primary
                          : theme.colorScheme.surface,
                      borderRadius:
                          BorderRadius.circular(SliderCaptcha.handleSize / 2),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1F000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Icon(
                      _passed ? Icons.check : Icons.keyboard_double_arrow_right,
                      size: 20,
                      color: _passed
                          ? Colors.white
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
