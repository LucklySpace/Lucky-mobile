import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../api/api_service.dart';
import '../../../models/message_receive.dart';
import '../dialog/app_dialog.dart';
import '../menu/long_press_menu.dart';
import 'bubble_frame.dart';

/// 图片消息气泡，messageContentType=100。
class ImageBubble extends StatelessWidget {
  const ImageBubble({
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

  static const _maxSize = AppSizes.spacing200;

  @override
  Widget build(BuildContext context) {
    final url =
        ImageMessageBody.fromMessageBody(message.messageBody)?.path ?? '';

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      child: LongPressMenu(
        items: [
          MenuItem(
            icon: Icons.document_scanner_outlined,
            title: 'chat.extract_text'.tr,
            onTap: () => _recognizeText(url),
          ),
        ],
        child: GestureDetector(
          onTap: () => Get.find<ChatController>().previewImage(message),
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: _maxSize,
              maxHeight: _maxSize,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSizes.radius12),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.shadow,
                  spreadRadius: AppSizes.spacing1,
                  blurRadius: AppSizes.spacing3,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSizes.radius12),
              child: Hero(
                // 与预览页同源，见 IMessage.imageHeroTag
                tag: message.imageHeroTag,
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  // 气泡最大 200pt，按像素密度降采样解码：几 MB 原图直接解码是几十 MB 位图
                  memCacheWidth:
                      (_maxSize * MediaQuery.of(context).devicePixelRatio)
                          .round(),
                  placeholder: (_, __) =>
                      const Center(child: CircularProgressIndicator()),
                  errorWidget: (_, __, ___) =>
                      const Icon(Icons.error, color: AppColors.error),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _recognizeText(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      Get.snackbar('info'.tr, 'chat.ocr_remote_only'.tr,
          snackPosition: SnackPosition.BOTTOM);
      return;
    }

    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );
    final result = await ApiService.to.recognizeImageText(url);
    if (Get.isDialogOpen == true) Get.back();

    final text = result.data?.trim() ?? '';
    if (!result.isSuccess || text.isEmpty) {
      Get.snackbar(
        'info'.tr,
        result.isSuccess ? 'chat.ocr_empty'.tr : result.message,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    final copy = await AppDialog.viewText(
      title: 'chat.ocr_result'.tr,
      text: text,
      actionText: 'chat.copy'.tr,
    );
    if (copy) {
      await Clipboard.setData(ClipboardData(text: text));
      Get.snackbar('info'.tr, 'chat.copied'.tr,
          snackPosition: SnackPosition.BOTTOM);
    }
  }
}
