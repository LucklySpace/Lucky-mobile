import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/app_config.dart';
import '../../../models/message_receive.dart';
import '../../../controller/chat_controller.dart';
import 'bubble_frame.dart';

/// 表情包（贴纸）气泡，messageContentType=130。
///
/// 图片地址取自 [StickerMessageBody.url]——它由发送端直接内嵌进消息体，
/// **不是**图片消息的 `path`。此前贴纸被按 ImageMessageBody 解析（读 path），
/// 拿到 null 后回退成文本气泡，表现为「收到一条空白消息」。
///
/// 贴纸按主流 IM 惯例不套气泡底色、不显示昵称时间行，直接贴图。
class StickerBubble extends StatelessWidget {
  const StickerBubble({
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

  static const double _size = 120;

  @override
  Widget build(BuildContext context) {
    final url = AppConfig.getFullUrl(
      StickerMessageBody.fromMessageBody(message.messageBody)?.url,
    );

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      showMeta: false,
      child: SizedBox(
        width: _size,
        height: _size,
        child: url.isEmpty
            ? const Icon(Icons.broken_image_outlined)
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                // 贴纸显示 120pt，按像素密度降采样解码
                memCacheWidth:
                    (_size * MediaQuery.of(context).devicePixelRatio).round(),
                errorWidget: (_, __, ___) =>
                    const Icon(Icons.broken_image_outlined),
              ),
      ),
    );
  }
}
