import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_message.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/message_receive.dart';
import 'bubble_frame.dart';

/// 合并转发「聊天记录」卡片气泡（[MessageContentType.forward]=340）。
///
/// 与 lucky-client `ForwardCard.vue` 跨端对齐：展示标题、前若干条「发送人: 摘要」预览、
/// 以及「共 N 条消息」脚注。
class ForwardBubble extends StatelessWidget {
  static const int _previewLimit = 3;

  final IMessage message;
  final bool isMe;
  final String name;
  final String avatar;

  const ForwardBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.name,
    required this.avatar,
  });

  ForwardMessageBody? get forwardBody =>
      ForwardMessageBody.fromMessageBody(message.messageBody);

  @override
  Widget build(BuildContext context) {
    final body = forwardBody;
    if (body == null) {
      return const SizedBox.shrink();
    }

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      child: _buildCard(context, body),
    );
  }

  Widget _buildCard(BuildContext context, ForwardMessageBody body) {
    final previews = body.records.take(_previewLimit).toList();
    return Container(
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.all(AppSizes.spacing12),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius8),
        border: Border.all(color: AppColors.themed.divider),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            body.title,
            style: TextStyle(
              fontSize: AppSizes.font14,
              fontWeight: FontWeight.w600,
              color: AppColors.themed.textPrimary,
            ),
          ),
          const SizedBox(height: AppSizes.spacing8),
          for (final r in previews)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSizes.spacing2),
              child: Text(
                _recordLine(r),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppSizes.font12,
                  color: AppColors.themed.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: AppSizes.spacing4),
          Divider(height: 1, color: AppColors.themed.divider),
          const SizedBox(height: AppSizes.spacing4),
          Text(
            'chat.forward_card_count'
                .trParams({'count': '${body.records.length}'}),
            style: TextStyle(
              fontSize: AppSizes.font12,
              color: AppColors.themed.textHint,
            ),
          ),
        ],
      ),
    );
  }

  String _recordLine(ForwardRecord r) {
    final speaker = (r.name != null && r.name!.isNotEmpty) ? '${r.name}: ' : '';
    return '$speaker${_previewOf(r)}';
  }

  /// 按内容类型给出简短摘要，非文本类走占位标签。
  String _previewOf(ForwardRecord r) {
    final type = MessageContentType.fromCode(r.messageContentType);
    if (type.isTextType) {
      final text = r.messageBody['text']?.toString() ?? '';
      return text.isEmpty ? 'msg_preview.message'.tr : text;
    }
    switch (type) {
      case MessageContentType.image:
      case MessageContentType.gif:
        return 'msg_preview.image'.tr;
      case MessageContentType.video:
        return 'msg_preview.video'.tr;
      case MessageContentType.audio:
        return 'msg_preview.audio'.tr;
      case MessageContentType.sticker:
        return 'msg_preview.sticker'.tr;
      case MessageContentType.forward:
        return 'msg_preview.forward'.tr;
      case MessageContentType.location:
        return 'msg_preview.location'.tr;
      default:
        if (type.isFileType) return 'msg_preview.file'.tr;
        return 'msg_preview.message'.tr;
    }
  }
}
