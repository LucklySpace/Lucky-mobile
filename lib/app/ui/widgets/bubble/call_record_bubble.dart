import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_message.dart';
import '../../../../constants/app_sizes.dart';
import '../../../models/message_receive.dart';
import '../../../controller/chat_controller.dart';
import 'bubble_frame.dart';

/// 通话记录气泡，messageContentType=600（CALL_RECORD）。
///
/// 通话结束后由 im-live 落库并投递。文案要区分主叫/被叫视角——同一条「已取消」，
/// 主叫看到的是「已取消」，被叫看到的应是「对方已取消」；靠消息体的 `initiatorId`
/// 与当前用户比对得出，这也是服务端要带这个字段的原因。
class CallRecordBubble extends StatelessWidget {
  const CallRecordBubble({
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
    final body = CallRecordMessageBody.fromMessageBody(message.messageBody);
    final isVideo = body?.callMediaType != CallMediaType.voice.code;
    final colors = AppColors.themed;

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      showMeta: false,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing12,
          vertical: AppSizes.spacing8,
        ),
        decoration: BoxDecoration(
          color: colors.cardSurface,
          // 与其它消息气泡统一圆角
          borderRadius: BorderRadius.circular(AppSizes.radius12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isVideo ? Icons.videocam_outlined : Icons.call_outlined,
              size: AppSizes.iconMedium,
              color: colors.textSecondary,
            ),
            const SizedBox(width: AppSizes.spacing8),
            Text(
              _describe(body),
              style: TextStyle(
                fontSize: AppSizes.font14,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [isMe] 为「这条记录展示在我这一侧」，即我是这条消息的发送方。
  /// 结合 initiatorId 判断我是不是通话发起人，从而决定用「我」还是「对方」的口吻。
  String _describe(CallRecordMessageBody? body) {
    if (body == null) return 'call.record'.tr;

    final iAmInitiator =
        body.initiatorId != null && body.initiatorId == message.fromId && isMe;

    switch (body.callResult) {
      case 0: // COMPLETED
        return 'call.duration'
            .trParams({'duration': _formatDuration(body.durationSec ?? 0)});
      case 1: // CANCELED——主叫在对方接听前取消
        return iAmInitiator ? 'call.canceled_self'.tr : 'call.canceled_peer'.tr;
      case 2: // REJECTED——被叫拒绝
        return iAmInitiator ? 'call.rejected_peer'.tr : 'call.rejected_self'.tr;
      case 3: // NO_ANSWER
        return iAmInitiator
            ? 'call.no_answer_peer'.tr
            : 'call.no_answer_self'.tr;
      case 4: // FAILED
        return 'call.interrupted'.tr;
      case 5: // BUSY——被叫忙线（对齐微信：主叫「对方忙线中」/被叫「忙线未接听」）
        return iAmInitiator ? 'call.busy_peer'.tr : 'call.busy_missed'.tr;
      default:
        return 'call.record'.tr;
    }
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '00:00';
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = rest.toString().padLeft(2, '0');
    return '$mm:$ss';
  }
}
