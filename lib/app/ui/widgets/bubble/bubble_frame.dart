import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../models/message_status.dart';
import '../icon/icon_font.dart';

/// 消息气泡的公共骨架：左右布局 + 头像 + 昵称/时间。
///
/// 此前每个气泡（image/video/file/text/group_invite/sticker/audio）都各自复制了一份
/// 一模一样的 `_buildAvatar` 和 `_buildTimeAndName`，共 7 份。任何一处改动（比如头像圆角、
/// 点头像跳资料页）都得改 7 遍，且很容易漏。这里收成单一来源，气泡只需给出「内容」本身。
class BubbleFrame extends StatelessWidget {
  const BubbleFrame({
    super.key,
    required this.isMe,
    required this.name,
    required this.avatar,
    required this.senderId,
    required this.messageTime,
    required this.child,
    this.showMeta = true,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.sendStatus = MessageSendStatus.sent,
    this.onResend,
  });

  /// 发送状态（仅自己发的消息有意义）
  final MessageSendStatus sendStatus;

  /// 点击「重发」——失败态的感叹号可点
  final VoidCallback? onResend;

  /// 是否本人发送（决定气泡靠左还是靠右）
  final bool isMe;

  /// 发送者昵称（群聊里显示在气泡上方）
  final String name;

  /// 发送者头像 URL
  final String avatar;

  /// 发送者 userId（点头像跳资料页用）
  final String senderId;

  /// 消息时间戳（毫秒）
  final int messageTime;

  /// 气泡内容
  final Widget child;

  /// 是否显示昵称+时间行（贴纸/通话记录等无需）
  final bool showMeta;

  final CrossAxisAlignment crossAxisAlignment;

  static const double avatarSize = AppSizes.spacing40;
  static const double _avatarRadius = AppSizes.radius8;

  @override
  Widget build(BuildContext context) {
    // 自己发的、且处于非终态（发送中/排队/失败）时，气泡靠内一侧并排一个状态指示器。
    // 关键：指示器与气泡**垂直居中**，不再用固定 top 偏移硬凑——后者在单行文本、多行文本、
    // 语音等不同气泡高度下位置都会发歪，只有某一种高度看着对。
    final bool showStatus = isMe && !sendStatus.isSent;
    Widget bubble = child;
    if (showStatus) {
      bubble = Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _SendStatusIndicator(status: sendStatus, onResend: onResend),
          const SizedBox(width: AppSizes.spacing8),
          Flexible(child: child),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing8,
      ),
      child: Row(
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isMe) ...[
            MessageAvatar(
              avatar: avatar,
              senderId: senderId,
              tappable: true,
            ),
            const SizedBox(width: AppSizes.spacing8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment:
                  isMe ? CrossAxisAlignment.end : crossAxisAlignment,
              children: [
                // 只在群聊/收到消息且有昵称时显示发送者名；时间统一由消息列表中的
                // 友好时间分隔展示，气泡上不再重复显示时间。
                if (showMeta && !isMe && name.isNotEmpty) ...[
                  _MessageMeta(name: name),
                  const SizedBox(height: AppSizes.spacing4),
                ],
                bubble,
              ],
            ),
          ),
          if (isMe) ...[
            const SizedBox(width: AppSizes.spacing8),
            MessageAvatar(
              avatar: avatar,
              senderId: senderId,
              tappable: false,
            ),
          ],
        ],
      ),
    );
  }
}

/// 发送状态指示。三种非终态各有各的含义，**不能混为一谈**：
/// - 发送中：转圈；
/// - 排队中（网络不通）：时钟——网络恢复后会自动重发，用户什么都不用做，
///   所以**不能显示成红色感叹号**，那会让人以为需要自己处理；点它可以不等自动重试、立即重发；
/// - 失败（服务端拒绝）：红色感叹号，必须由用户手动决定是否重发。
///
/// 失败态**不弹 toast**——气泡旁边这个红点已经把「哪条没发出去」说清楚了，
/// 而 toast 既指不到具体是哪条，也在用户滑走后就消失了。
class _SendStatusIndicator extends StatelessWidget {
  const _SendStatusIndicator({required this.status, this.onResend});

  final MessageSendStatus status;
  final VoidCallback? onResend;

  static const double _size = 16;

  @override
  Widget build(BuildContext context) {
    if (status.isSent) return const SizedBox.shrink();

    final Widget indicator = switch (status) {
      MessageSendStatus.sending => SizedBox(
          width: _size,
          height: _size,
          child: CircularProgressIndicator(
            strokeWidth: 1.6,
            color: AppColors.themed.textHint,
          ),
        ),
      MessageSendStatus.queued => Tooltip(
          message: 'bubble.queued_offline'.tr,
          child: GestureDetector(
            onTap: onResend,
            child: Icon(
              Icons.schedule,
              size: _size + 4,
              color: AppColors.themed.textHint,
            ),
          ),
        ),
      _ => Tooltip(
          message: 'bubble.send_failed_retry'.tr,
          child: GestureDetector(
            onTap: onResend,
            child: const Icon(
              Icons.error,
              size: _size + 4,
              color: AppColors.error,
            ),
          ),
        ),
    };

    // 垂直位置由外层「与气泡并排且居中」的 Row 负责，这里不再加固定偏移（否则会发歪）。
    return indicator;
  }
}

/// 消息头像。点击跳对方资料页（自己的头像不可点）。
class MessageAvatar extends StatelessWidget {
  const MessageAvatar({
    super.key,
    required this.avatar,
    required this.senderId,
    this.tappable = true,
    this.size = BubbleFrame.avatarSize,
  });

  final String avatar;
  final String senderId;
  final bool tappable;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = _placeholder();

    return GestureDetector(
      onTap: tappable && senderId.isNotEmpty
          ? () => Get.toNamed(
                '${Routes.HOME}${Routes.FRIEND_PROFILE}',
                arguments: {'userId': senderId},
              )
          : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(BubbleFrame._avatarRadius),
        child: avatar.isEmpty
            ? placeholder
            : CachedNetworkImage(
                imageUrl: avatar,
                width: size,
                height: size,
                fit: BoxFit.cover,
                // 按显示尺寸×像素密度降采样解码：头像遍布每行，全尺寸解码进内存是滚动掉帧+内存飙的主因
                memCacheWidth:
                    (size * MediaQuery.of(context).devicePixelRatio).round(),
                placeholder: (_, __) => placeholder,
                errorWidget: (_, __, ___) => placeholder,
              ),
      ),
    );
  }

  Widget _placeholder() {
    final colors = AppColors.themed;
    return Container(
      width: size,
      height: size,
      color: colors.border,
      child: Iconfont.buildIcon(
        icon: Iconfont.person,
        size: AppSizes.iconMedium,
        color: colors.textHint,
      ),
    );
  }
}

/// 发送者昵称行（群聊/收到消息用）。时间不在这里显示——列表已有友好时间分隔。
class _MessageMeta extends StatelessWidget {
  const _MessageMeta({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Text(
      name,
      style: TextStyle(
        fontSize: AppSizes.font12,
        color: AppColors.themed.textSecondary,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}
