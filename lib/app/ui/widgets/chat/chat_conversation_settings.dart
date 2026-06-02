import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/chats.dart';
import '../profile/profile_section_widgets.dart';

/// 会话通用设置：免打扰、置顶、查找记录、清空聊天记录
class ChatConversationSettings extends StatefulWidget {
  const ChatConversationSettings({
    super.key,
    required this.chat,
    this.leadingTiles = const [],
    this.showSearch = true,
    this.clearConfirmMessage,
  });

  final Chats chat;
  final List<Widget> leadingTiles;
  final bool showSearch;
  final String? clearConfirmMessage;

  @override
  State<ChatConversationSettings> createState() =>
      _ChatConversationSettingsState();
}

class _ChatConversationSettingsState extends State<ChatConversationSettings> {
  late bool _isMute;
  late bool _isTop;
  bool _clearing = false;

  ChatController get _controller => Get.find<ChatController>();

  @override
  void initState() {
    super.initState();
    _syncFromChat(widget.chat);
  }

  void _syncFromChat(Chats chat) {
    _isMute = chat.isMute == 1;
    _isTop = chat.isTop == 1;
  }

  Future<void> _toggleMute(bool value) async {
    setState(() => _isMute = value);
    final ok = await _controller.updateChatSettings(widget.chat, isMute: value);
    if (!ok && mounted) setState(() => _isMute = !value);
  }

  Future<void> _toggleTop(bool value) async {
    setState(() => _isTop = value);
    final ok = await _controller.updateChatSettings(widget.chat, isTop: value);
    if (!ok && mounted) setState(() => _isTop = !value);
  }

  Future<void> _clearHistory() async {
    final confirm = await Get.dialog<bool>(
      AlertDialog(
        title: Text('chat_info.clear_history'.tr),
        content: Text(
          widget.clearConfirmMessage ?? 'chat_info.clear_confirm'.tr,
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('cancel'.tr),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: Text(
              'confirm'.tr,
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (confirm != true || _clearing) return;

    setState(() => _clearing = true);
    try {
      final ok = await _controller.clearChatHistory(widget.chat);
      if (ok) {
        Get.snackbar(
          'common.tip'.tr,
          'chat_info.cleared'.tr,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ProfileSectionWidgets.surfaceSection(
          children: [
            ...widget.leadingTiles,
            ProfileSectionWidgets.switchTile(
              title: 'chat_info.mute'.tr,
              value: _isMute,
              onChanged: _toggleMute,
            ),
            ProfileSectionWidgets.switchTile(
              title: 'chat_info.pin'.tr,
              value: _isTop,
              onChanged: _toggleTop,
            ),
            if (widget.showSearch)
              ProfileSectionWidgets.settingTile(
                title: 'chat_info.search_records'.tr,
                showDivider: false,
                onTap: () => Get.toNamed('${Routes.HOME}${Routes.SEARCH}'),
              ),
          ],
        ),
        ProfileSectionWidgets.sectionGap(),
        ProfileSectionWidgets.surfaceSection(
          children: [
            ProfileSectionWidgets.settingTile(
              title: 'chat_info.clear_history'.tr,
              showArrow: false,
              showDivider: false,
              textColor: AppColors.error,
              onTap: _clearing ? null : _clearHistory,
            ),
          ],
        ),
      ],
    );
  }
}
