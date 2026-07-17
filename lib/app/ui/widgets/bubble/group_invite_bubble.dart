import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_message.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/message_receive.dart';

/// 群邀请 / 入群审批消息气泡（401 / 413）
class GroupInviteBubble extends StatefulWidget {
  final IMessage message;
  final bool isMe;
  final String name;
  final String avatar;

  const GroupInviteBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.name,
    required this.avatar,
  });

  @override
  State<GroupInviteBubble> createState() => _GroupInviteBubbleState();
}

class _GroupInviteBubbleState extends State<GroupInviteBubble> {
  bool _processing = false;

  GroupInviteMessageBody? get _body =>
      GroupInviteMessageBody.fromMessageBody(widget.message.messageBody);

  ChatController get _controller => Get.find<ChatController>();

  bool get _isJoinApprove =>
      widget.message.messageContentType ==
      MessageContentType.joinApproveGroup.code;

  bool get _isInvitee {
    final body = _body;
    if (body?.userId == null || body!.userId!.isEmpty) return false;
    return body.userId == _controller.userId.value;
  }

  bool get _isAdminApprover {
    final body = _body;
    if (!_isJoinApprove || body?.groupId == null) return false;
    return _controller.group.hasAdminPermission(body!.groupId!);
  }

  bool get _canApprove => _isInvitee || _isAdminApprover;

  Future<void> _handleApprove(bool accept) async {
    final body = _body;
    if (body == null || !body.isPending || _processing || !_canApprove) return;
    if (body.requestId == null || body.groupId == null) {
      Get.snackbar('info'.tr, 'group_invite.incomplete'.tr);
      return;
    }

    setState(() => _processing = true);
    final ok = _isAdminApprover
        ? await _controller.group.approveInviteAsAdmin(
            requestId: body.requestId!,
            groupId: body.groupId!,
            accept: accept,
          )
        : await _controller.group.approveGroupInvite(
            requestId: body.requestId!,
            groupId: body.groupId!,
            inviterId: body.inviterId ?? '',
            accept: accept,
          );

    if (ok) {
      final updatedBody = body.copyWith(approveStatus: accept ? 1 : 2);
      final updated = IMessage(
        fromId: widget.message.fromId,
        messageTempId: widget.message.messageTempId,
        messageId: widget.message.messageId,
        messageContentType: widget.message.messageContentType,
        messageBody: updatedBody,
        messageTime: widget.message.messageTime,
        readStatus: widget.message.readStatus,
        sequence: widget.message.sequence,
        extra: widget.message.extra,
        replyMessage: widget.message.replyMessage,
        mentionedUserIds: widget.message.mentionedUserIds,
        mentionAll: widget.message.mentionAll,
        toId: widget.message.toId,
        groupId: widget.message.groupId,
        messageType: widget.message.messageType,
      );
      await _controller.message.patchMessage(updated);

      if (accept && body.groupId != null && _isInvitee) {
        await _controller.openGroupChat(
          body.groupId!,
          name: body.groupName,
          avatar: body.groupAvatar,
        );
      }
    }

    if (mounted) setState(() => _processing = false);
  }

  @override
  Widget build(BuildContext context) {
    final body = _body;
    final groupName = _isJoinApprove
        ? (body?.userName?.isNotEmpty == true
            ? 'group_invite.apply_join'.trParams({'name': body!.userName!})
            : 'group_invite.approve_title'.tr)
        : (body?.groupName ?? 'group_invite.invite_title'.tr);
    final groupAvatar = AppConfig.getFullUrl(body?.groupAvatar ?? '');

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing8,
      ),
      child: Row(
        mainAxisAlignment:
            widget.isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          Container(
            width: 260,
            decoration: BoxDecoration(
              color: AppColors.themed.cardSurface,
              borderRadius: BorderRadius.circular(AppSizes.radius12),
              border: Border.all(color: AppColors.themed.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSizes.spacing12),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppSizes.radius8),
                        child: groupAvatar.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: groupAvatar,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 48,
                                height: 48,
                                color: AppColors.themed.pageBackground,
                                child: const Icon(Icons.groups_outlined),
                              ),
                      ),
                      const SizedBox(width: AppSizes.spacing12),
                      Expanded(
                        child: Text(
                          groupName,
                          style: const TextStyle(
                            fontSize: AppSizes.font16,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppColors.themed.divider),
                Padding(
                  padding: const EdgeInsets.all(AppSizes.spacing12),
                  child: _buildFooter(body),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(GroupInviteMessageBody? body) {
    if (body == null) {
      return Text('group_invite.invalid'.tr,
          style: TextStyle(color: AppColors.themed.textHint));
    }

    if (body.isPending) {
      if (_canApprove) {
        final acceptLabel =
            _isAdminApprover ? 'group.agree'.tr : 'group_invite.accept'.tr;
        final rejectLabel = 'group.refuse'.tr;
        return Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _processing ? null : () => _handleApprove(false),
                child: Text(rejectLabel),
              ),
            ),
            const SizedBox(width: AppSizes.spacing8),
            Expanded(
              child: ElevatedButton(
                onPressed: _processing ? null : () => _handleApprove(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                child: _processing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(acceptLabel),
              ),
            ),
          ],
        );
      }
      return Center(
        child: Text(
          _isJoinApprove
              ? 'group_invite.waiting_admin'.tr
              : 'group_invite.waiting_peer'.tr,
          style: TextStyle(color: AppColors.themed.textHint),
        ),
      );
    }

    if (body.isApproved) {
      return Center(
        child: Text(
          _isJoinApprove
              ? 'group_invite.approved'.tr
              : 'group_invite.accepted'.tr,
          style: const TextStyle(color: AppColors.primary),
        ),
      );
    }

    return Center(
      child: Text(
        _isJoinApprove
            ? 'group_invite.rejected_join'.tr
            : 'group_invite.rejected_invite'.tr,
        style: TextStyle(color: AppColors.themed.textHint),
      ),
    );
  }
}
