import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // 用于Clipboard
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../api/api_service.dart';
import '../../../models/message_receive.dart';
import '../../../services/client_config_store.dart';
import '../../../services/risk_actions.dart';
import '../chat/forward_target_sheet.dart';
import '../dialog/app_dialog.dart';
import '../emoji/twemoji_text.dart';
import 'bubble_frame.dart';

class MessageBubble extends StatefulWidget {
  final IMessage message;
  final bool isMe;
  final String name;
  final String avatar;

  const MessageBubble({
    Key? key,
    required this.message,
    required this.isMe,
    required this.name,
    required this.avatar,
  }) : super(key: key);

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  // 管理所有 link recognizers，以便在 dispose 时释放（避免内存泄漏）
  final List<TapGestureRecognizer> _recognizers = [];

  static final _textStyle = TextStyle(
    fontSize: AppSizes.font16,
    color: AppColors.themed.textPrimary,
    height: 1.25,
  );

  static const _linkStyle = TextStyle(
    fontSize: AppSizes.font16,
    color: AppColors.primary,
    decoration: TextDecoration.underline,
  );

  // 更通用的 URL 正则（支持可选 scheme、可选 www、匹配二级及以上域名和端口与路径）
  static final RegExp _urlRegex = RegExp(
    r'((?:https?:\/\/)?(?:www\.)?[A-Za-z0-9\-._~%]+\.[A-Za-z]{2,}(?::\d{1,5})?(?:[\/?#][^\s]*)?)',
    caseSensitive: false,
  );

  @override
  void dispose() {
    // 释放所有 recognizers
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMe = widget.isMe;
    final message = widget.message;

    return BubbleFrame(
      isMe: isMe,
      name: widget.name,
      avatar: widget.avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      child: GestureDetector(
        onLongPress: () => _showPopupMenu(context),
        child: Container(
          key: _containerKey, // 添加key以便获取容器位置
          padding: const EdgeInsets.all(AppSizes.spacing8),
          decoration: BoxDecoration(
            color: isMe
                ? AppColors.primary.withValues(alpha: 0.2)
                : AppColors.themed.cardSurface,
            // 四角统一圆角，与图片/视频气泡一致（不再用不对称尖尾角）
            borderRadius: BorderRadius.circular(AppSizes.radius12),
          ),
          child: _buildContentWithReply(context),
        ),
      ),
    );
  }

  // 添加一个GlobalKey用于获取Container的位置
  final GlobalKey _containerKey = GlobalKey();

  /// 改为底部横向菜单（每个 item：icon 在上，文字在下）
  /// 菜单宽度自适应项目数量，位置避免超出屏幕边界
  /// 调整了菜单高度以适应更小的菜单项
  void _showPopupMenu(BuildContext context) async {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final RenderBox containerBox =
        _containerKey.currentContext!.findRenderObject() as RenderBox;
    final Offset position = containerBox.localToGlobal(
      Offset.zero,
      ancestor: overlay,
    );

    // 构建菜单项列表
    List<Widget> menuItems = [
      _buildPopupMenuItem('copy', Icons.copy, 'chat.copy'.tr),
      _buildVerticalDivider(),
      _buildPopupMenuItem('reply', Icons.reply, 'chat.quote'.tr),
      _buildVerticalDivider(),
      _buildPopupMenuItem('translate', Icons.translate, 'chat.translate'.tr),
      _buildVerticalDivider(),
      _buildPopupMenuItem('delete', Icons.delete, 'chat.delete'.tr),
      _buildVerticalDivider(),
      _buildPopupMenuItem('forward', Icons.forward, 'chat.forward'.tr),
      _buildVerticalDivider(),
      _buildPopupMenuItem(
          'multiSelect', Icons.checklist, 'chat.multi_select'.tr),
    ];

    // 本人消息且撤回开关开启、仍在撤回时间窗内才显示撤回项（与后端 im_config 同源，
    // 对齐桌面端：撤回总开关 im.message.recall.enabled + 时间窗 message.recall.timeout-sec）。
    if (_canRecall()) {
      menuItems.insert(3, _buildVerticalDivider());
      menuItems.insert(
          4, _buildPopupMenuItem('retract', Icons.undo, 'chat.recall'.tr));
    }

    // 举报入口：受服务端 report 开关 gate 显隐
    if (ClientConfigStore.getBool('im.risk.report.enabled', true)) {
      menuItems.add(_buildVerticalDivider());
      menuItems
          .add(_buildPopupMenuItem('report', Icons.flag, 'risk.report'.tr));
    }

    // 计算菜单宽度：每个项目40px宽 + 分割线1px宽 + 项目间间距
    const double itemWidth = AppSizes.spacing40; // 从60减少到40
    const double dividerWidth = AppSizes.spacing1;
    final double menuWidth = ((menuItems.length + 1) ~/ 2) * itemWidth +
        (menuItems.length ~/ 2) * dividerWidth;

    // 确保菜单位置不会超出屏幕边界
    double leftPosition =
        position.dx + containerBox.size.width / 2 - menuWidth / 2;

    // 避免左侧超出屏幕
    if (leftPosition < AppSizes.spacing10) {
      leftPosition = AppSizes.spacing10;
    }

    // 避免右侧超出屏幕
    if (leftPosition + menuWidth > overlay.size.width - AppSizes.spacing10) {
      leftPosition = overlay.size.width - menuWidth - AppSizes.spacing10;
    }

    // 创建一个自定义的菜单界面，带有小箭头指向消息气泡
    showDialog(
      context: context,
      barrierColor: Colors.transparent, // 透明遮罩
      builder: (BuildContext context) {
        return GestureDetector(
          onTap: () {
            Navigator.of(context).pop(); // 点击任意位置关闭菜单
          },
          child: Material(
            color: Colors.transparent,
            child: Stack(
              children: [
                Positioned(
                  left: leftPosition,
                  top: position.dy - AppSizes.spacing80, // 从100减少到80以适应更小的菜单项
                  child: CustomPaint(
                    painter: BubbleMenuPainter(),
                    child: Container(
                      width: menuWidth, // 自适应宽度
                      height: AppSizes.spacing60, // 从80减少到60以适应更小的菜单项
                      decoration: BoxDecoration(
                        color: AppColors.themed.cardSurface,
                        borderRadius: BorderRadius.circular(AppSizes.radius8),
                        boxShadow: const [
                          BoxShadow(
                            color: AppColors.shadow,
                            blurRadius: AppSizes.radius8,
                            offset: Offset(0, AppSizes.spacing2),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 2), // 为小箭头留出空间
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: menuItems,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 构建垂直分割线
  /// 用于分隔不同的菜单项，提高视觉清晰度
  /// 调整了高度以适应更小的菜单项
  Widget _buildVerticalDivider() {
    return Container(
      width: AppSizes.spacing1,
      height: AppSizes.spacing20, // 从30减少到20以适应更小的菜单项
      color: AppColors.themed.divider,
    );
  }

  /// 构建自定义样式的菜单项
  /// 包含图标和文字标签，采用垂直布局（图标在上，文字在下）
  /// 调整了尺寸使其更紧凑
  Widget _buildPopupMenuItem(String value, IconData icon, String text) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).pop(); // 关闭菜单
        // 延迟执行操作，确保菜单已关闭
        Future.delayed(const Duration(milliseconds: 100), () {
          switch (value) {
            case 'copy':
              _copyMessage();
              break;
            case 'delete':
              _deleteMessage();
              break;
            case 'reply':
              Get.find<ChatController>().message.beginReply(widget.message);
              break;
            case 'translate':
              _translateMessage();
              break;
            case 'retract':
              _retractMessage();
              break;
            case 'forward':
              _forwardMessage();
              break;
            case 'multiSelect':
              Get.find<ChatController>().enterSelectionMode(widget.message);
              break;
            case 'report':
              _reportMessage();
              break;
          }
        });
      },
      child: Container(
        width: AppSizes.spacing40, // 从60减少到40
        padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: AppSizes.iconSmall, color: AppColors.primary),
            // 图标从20减少到16
            const SizedBox(height: AppSizes.spacing2),
            // 间距从3减少到2
            Text(
              text,
              style: TextStyle(
                fontSize: AppSizes.font10, // 字体从12减少到10
                color: AppColors.themed.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _copyMessage() {
    final text =
        TextMessageBody.fromMessageBody(widget.message.messageBody)?.text ?? '';
    if (text.isNotEmpty) {
      Clipboard.setData(ClipboardData(text: text));
      Get.snackbar('info'.tr, 'chat.copied'.tr);
    }
  }

  void _deleteMessage() {
    // 本地删除（微信语义：仅删本端）
    Get.find<ChatController>().message.deleteMessagesLocal([widget.message]);
  }

  Future<void> _translateMessage() async {
    final text = widget.message.getMessageBodyText().trim();
    if (text.isEmpty) return;
    final target = Get.locale?.languageCode == 'en' ? 'zh-CN' : 'en';
    final response = await ApiService.to.translateMessage(
      messageId: widget.message.messageId,
      text: text,
      targetLang: target,
    );
    final translated = response.data?['translatedText']?.toString();
    if (!response.isSuccess || translated == null || translated.isEmpty) {
      Get.snackbar('info'.tr, response.message);
      return;
    }
    await AppDialog.confirm(
      title: 'chat.translation'.tr,
      content: translated,
      cancelText: 'close'.tr,
      confirmText: 'chat.copy'.tr,
    ).then((copy) {
      if (copy) Clipboard.setData(ClipboardData(text: translated));
    });
  }

  /// 是否可撤回：本人消息 + 撤回总开关开启 + 仍在撤回时间窗内（服务端亦强校验，此处提前隐藏入口）。
  /// 含 elapsed>=0 守卫，避免时钟偏移/未来时间戳把历史消息误判为可撤回。
  bool _canRecall() {
    if (!widget.isMe || !ClientConfigStore.recallEnabled) return false;
    final t = widget.message.messageTime;
    if (t <= 0) return false;
    final elapsed = DateTime.now().millisecondsSinceEpoch - t;
    return elapsed >= 0 && elapsed <= ClientConfigStore.recallWindow.inMilliseconds;
  }

  void _retractMessage() {
    // 走真实撤回链路（HTTP recall + 广播）
    Get.find<ChatController>().recallMessage(widget.message);
  }

  /// 举报本条消息：单聊→PRIVATE_MESSAGE，群聊→GROUP_MESSAGE，targetId 为 messageId。
  void _reportMessage() {
    final message = widget.message;
    final targetType = message.isSingleMessage
        ? 'PRIVATE_MESSAGE'
        : message.isGroupMessage
            ? 'GROUP_MESSAGE'
            : null;
    if (targetType == null) return;
    RiskActions.report(targetType: targetType, targetId: message.messageId);
  }

  Future<void> _forwardMessage() async {
    final targets = await ForwardTargetSheet.show(context);
    if (targets == null || targets.isEmpty) return;
    final controller = Get.find<ChatController>();
    for (final target in targets) {
      await controller.message.forwardMessage(widget.message, target);
    }
    Get.snackbar('info'.tr, 'chat.forwarded'.tr);
  }

  Widget _buildMessageContent(BuildContext context) {
    final text = widget.message.getMessageBodyText().trim();

    if (text.isEmpty) {
      return const SizedBox.shrink();
    }

    // 无 URL 的普通消息（绝大多数）：TwemojiText 做 emoji 图片化，跨端字形一致
    if (!containsUrl(text)) {
      return TwemojiText(text, style: _textStyle);
    }

    // 带 URL：拆 URL span，非 URL 段同样做 emoji 图片化
    final spans = _parseTextToSpans(text);
    return RichText(
      text: TextSpan(children: spans, style: _textStyle),
    );
  }

  Widget _buildContentWithReply(BuildContext context) {
    final reply = widget.message.replyMessage;
    final edited = widget.message.extra?['edited'] == true;
    if (reply == null && !edited) return _buildMessageContent(context);

    final preview = reply?.previewText?.trim() ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (reply != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSizes.spacing8,
              vertical: AppSizes.spacing6,
            ),
            decoration: BoxDecoration(
              color: AppColors.themed.pageBackground.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(AppSizes.radius8),
              border: const Border(
                left: BorderSide(color: AppColors.primary, width: 3),
              ),
            ),
            child: Text(
              preview.isEmpty ? 'chat.quote'.tr : preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppSizes.font13,
                color: AppColors.themed.textSecondary,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: AppSizes.spacing6),
        ],
        _buildMessageContent(context),
        if (edited) ...[
          const SizedBox(height: AppSizes.spacing4),
          Text(
            'chat.edited'.tr,
            style: TextStyle(
              fontSize: AppSizes.font10,
              color: AppColors.themed.textHint,
            ),
          ),
        ],
      ],
    );
  }

  /// emoji 图相对字号（与文本字号一致，略放大补偿视觉尺寸）
  double get _emojiSize => (_textStyle.fontSize ?? AppSizes.font16) * 1.2;

  /// -------------------------
  /// URL 相关独立方法（入口/工具）
  /// -------------------------

  /// 快速判断文本中是否含有 URL（基于正则）
  static bool containsUrl(String text) {
    if (text.isEmpty) return false;
    return _urlRegex.hasMatch(text);
  }

  /// 归一化 URL：若缺少 scheme，则自动补 https://
  static String normalizeUrl(String url) {
    if (url.isEmpty) return url;
    final trimmed = url.trim();

    // 如果已有 scheme
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme) {
      return trimmed;
    }

    // 否则补 https://
    return 'https://$trimmed';
  }

  /// 辅助：去掉前后的包裹符与尾部常见句末标点
  static String _trimEnclosingPunctuation(String s) {
    var t = s.trim();

    // 去掉前导左括号或引号
    while (t.isNotEmpty &&
        (t.codeUnitAt(0) == '('.codeUnitAt(0) ||
            t.codeUnitAt(0) == '"'.codeUnitAt(0) ||
            t.codeUnitAt(0) == '\''.codeUnitAt(0))) {
      t = t.substring(1).trim();
    }

    // 去掉尾部常见的标点 ) . , ; : ! ? " '
    while (t.isNotEmpty && _isTrailingPunctuation(t.codeUnitAt(t.length - 1))) {
      t = t.substring(0, t.length - 1).trim();
    }

    return t;
  }

  static bool _isTrailingPunctuation(int codeUnit) {
    const trailing = [
      41, // )
      46, // .
      44, // ,
      59, // ;
      58, // :
      33, // !
      63, // ?
      34, // "
      39, // '
    ];
    return trailing.contains(codeUnit);
  }

  /// -------------------------
  /// 文本 -> InlineSpan 解析
  /// -------------------------
  List<InlineSpan> _parseTextToSpans(String text) {
    // 释放旧 recognizers（如果有）并清空
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final List<InlineSpan> spans = [];

    // 使用正则匹配到所有 URL，循环拼接文本片段
    final matches = _urlRegex.allMatches(text).toList();
    if (matches.isEmpty) {
      // 防护：若正则没匹配到，整段做 emoji 图片化后返回
      spans.addAll(TwemojiText.buildInlineSpans(text, emojiSize: _emojiSize));
      return spans;
    }

    int lastEnd = 0;
    for (final match in matches) {
      final start = match.start;
      final end = match.end;

      // 前半段普通文本（emoji 图片化）
      if (start > lastEnd) {
        spans.addAll(TwemojiText.buildInlineSpans(
            text.substring(lastEnd, start),
            emojiSize: _emojiSize));
      }

      // raw url 可能包含末尾标点或前导括号，清理后再使用
      var rawUrl = match.group(0) ?? '';
      final cleaned = _trimEnclosingPunctuation(rawUrl);

      // 基本校验：Uri.tryParse 且含点（确保不是孤立的单词）
      final candidate = cleaned;
      final uri = Uri.tryParse(candidate);
      final hasDot = candidate.contains('.');
      final isValid =
          candidate.isNotEmpty && uri != null && (uri.hasScheme || hasDot);

      if (isValid) {
        // 点击打开：先 normalize，再跳转到 WebView 页面（你也可以直接 launch 外部浏览器）
        final recognizer = TapGestureRecognizer()
          ..onTap = () {
            final link = normalizeUrl(candidate);
            // 使用 Get 跳转到 WebView 页面，传入归一化链接
            Get.toNamed(Routes.WEB_VIEW, arguments: {'url': link});
          };
        _recognizers.add(recognizer);

        spans.add(TextSpan(
            text: candidate, style: _linkStyle, recognizer: recognizer));
      } else {
        // 非合法 URL，作为普通文本渲染
        spans.add(TextSpan(text: rawUrl));
      }

      lastEnd = end;
    }

    // 尾部普通文本（emoji 图片化）
    if (lastEnd < text.length) {
      spans.addAll(TwemojiText.buildInlineSpans(text.substring(lastEnd),
          emojiSize: _emojiSize));
    }

    return spans;
  }
}

/// 自定义绘制类，用于绘制带小箭头的菜单背景
/// 箭头位置会根据菜单宽度自动居中
/// 调整了箭头大小以适应更小的菜单
class BubbleMenuPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.themed.cardSurface
      ..style = PaintingStyle.fill;

    final path = Path();

    // 绘制气泡菜单主体（圆角矩形）
    final rect = Rect.fromLTWH(
        0, 0, size.width, size.height - AppSizes.spacing6); // 从8减少到6
    final rrect =
        RRect.fromRectAndRadius(rect, const Radius.circular(AppSizes.radius10));
    path.addRRect(rrect);

    // 绘制小箭头（指向消息气泡），位置根据菜单宽度自动居中
    // 调整了箭头大小以适应更小的菜单
    final arrowPath = Path();
    final centerX = size.width / 2;
    arrowPath.moveTo(
        centerX - AppSizes.spacing6, size.height - AppSizes.spacing6); // 从8减少到6
    arrowPath.lineTo(centerX, size.height);
    arrowPath.lineTo(
        centerX + AppSizes.spacing6, size.height - AppSizes.spacing6); // 从8减少到6
    arrowPath.lineTo(
        centerX - AppSizes.spacing6, size.height - AppSizes.spacing6); // 从8减少到6
    path.addPath(arrowPath, const Offset(0, 0));

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
