import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/chats.dart';
import '../icon/icon_font.dart';

/// 转发目标选择底部弹窗：从现有会话列表里多选目标，确认后返回选中的会话。
///
/// 单条转发与批量转发共用：调用 [show]，拿到 `List<Chats>` 后交给
/// `ChatController.forwardSelectedMessages` 或 `message.forwardMessage`。
class ForwardTargetSheet extends StatefulWidget {
  final List<Chats> chats;

  const ForwardTargetSheet({super.key, required this.chats});

  /// 弹出选择器，返回选中的会话；取消返回 null。
  static Future<List<Chats>?> show(BuildContext context) {
    final chats = Get.find<ChatController>().chatList.toList();
    return showModalBottomSheet<List<Chats>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.themed.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppSizes.radius16)),
      ),
      builder: (_) => ForwardTargetSheet(chats: chats),
    );
  }

  @override
  State<ForwardTargetSheet> createState() => _ForwardTargetSheetState();
}

class _ForwardTargetSheetState extends State<ForwardTargetSheet> {
  final Set<String> _selectedIds = {};

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(
          children: [
            _buildHeader(),
            Divider(height: 1, color: AppColors.themed.divider),
            Expanded(child: _buildList()),
            _buildConfirmBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing12,
      ),
      child: Row(
        children: [
          Text(
            'chat.forward_to'.tr,
            style: TextStyle(
              fontSize: AppSizes.font16,
              fontWeight: FontWeight.bold,
              color: AppColors.themed.textPrimary,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('cancel'.tr,
                style: TextStyle(color: AppColors.themed.textHint)),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (widget.chats.isEmpty) {
      return Center(
        child: Text('chat.no_conversations'.tr,
            style: TextStyle(color: AppColors.themed.textHint)),
      );
    }
    return ListView.separated(
      itemCount: widget.chats.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, indent: 72, color: AppColors.themed.divider),
      itemBuilder: (_, index) {
        final chat = widget.chats[index];
        final selected = _selectedIds.contains(chat.chatId);
        return Material(
          color: AppColors.themed.cardSurface,
          child: InkWell(
            onTap: () => _toggle(chat),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.spacing16,
                vertical: AppSizes.spacing10,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSizes.radius8),
                    child: chat.fullAvatar.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: chat.fullAvatar,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _avatar(),
                          )
                        : _avatar(),
                  ),
                  const SizedBox(width: AppSizes.spacing12),
                  Expanded(
                    child: Text(
                      chat.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppSizes.font16,
                        color: AppColors.themed.textPrimary,
                      ),
                    ),
                  ),
                  Checkbox(
                    value: selected,
                    activeColor: AppColors.primary,
                    onChanged: (_) => _toggle(chat),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildConfirmBar() {
    final count = _selectedIds.length;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.spacing12),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: count == 0 ? null : _confirm,
            child: Text(count == 0
                ? 'send'.tr
                : 'chat.send_with_count'.trParams({'count': '$count'})),
          ),
        ),
      ),
    );
  }

  void _toggle(Chats chat) {
    setState(() {
      if (!_selectedIds.add(chat.chatId)) {
        _selectedIds.remove(chat.chatId);
      }
    });
  }

  void _confirm() {
    final selected =
        widget.chats.where((c) => _selectedIds.contains(c.chatId)).toList();
    Navigator.of(context).pop(selected);
  }

  Widget _avatar() {
    return Container(
      width: 44,
      height: 44,
      color: AppColors.themed.pageBackground,
      alignment: Alignment.center,
      child: Icon(Iconfont.person, size: 22, color: AppColors.themed.textHint),
    );
  }
}
