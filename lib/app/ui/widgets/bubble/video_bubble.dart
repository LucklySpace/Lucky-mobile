import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../models/message_receive.dart';
import '../../../controller/chat_controller.dart';
import 'bubble_frame.dart';

/// 视频消息气泡，messageContentType=110。点击进全屏播放。
class VideoBubble extends StatelessWidget {
  const VideoBubble({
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
  Widget build(BuildContext context) {
    final body = VideoMessageBody.fromMessageBody(message.messageBody);
    final url = AppConfig.getFullUrl(body?.path);
    final duration = body?.duration ?? 0;

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      child: GestureDetector(
        onTap: url.isEmpty
            ? null
            : () => Get.toNamed(Routes.VIDEO_PREVIEW, arguments: {'url': url}),
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.spacing200,
            maxHeight: AppSizes.spacing200,
          ),
          width: AppSizes.spacing200,
          height: 150,
          decoration: BoxDecoration(
            color: AppColors.black,
            borderRadius: BorderRadius.circular(AppSizes.radius12),
            boxShadow: const [
              BoxShadow(
                color: AppColors.shadow,
                spreadRadius: AppSizes.spacing1,
                blurRadius: AppSizes.spacing3,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: AppSizes.spacing50,
                height: AppSizes.spacing50,
                decoration: const BoxDecoration(
                  color: AppColors.mask,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow,
                  color: AppColors.textWhite,
                  size: AppSizes.iconLarge,
                ),
              ),
              if (duration > 0)
                Positioned(
                  right: AppSizes.spacing8,
                  bottom: AppSizes.spacing8,
                  child: Text(
                    _formatDuration(duration),
                    style: const TextStyle(
                      color: AppColors.textWhite,
                      fontSize: AppSizes.font12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatDuration(int seconds) {
    final mm = (seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (seconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }
}
