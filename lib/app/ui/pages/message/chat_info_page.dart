import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/chats.dart';
import '../../widgets/chat/chat_conversation_settings.dart';
import '../../widgets/profile/profile_section_widgets.dart';

/// 单聊会话信息：免打扰、置顶、清空记录（与后端 /api/chat 对齐）
class ChatInfoPage extends StatefulWidget {
  const ChatInfoPage({super.key});

  @override
  State<ChatInfoPage> createState() => _ChatInfoPageState();
}

class _ChatInfoPageState extends State<ChatInfoPage> {
  late final Chats _chat;

  ChatController get _controller => Get.find<ChatController>();

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    final chat = args['chat'] as Chats? ?? _controller.currentChat.value;
    if (chat == null || chat.chatId.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Get.back());
    }
    _chat = chat ?? _controller.currentChat.value!;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('chat_info.title'.tr),
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: Get.back,
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            ProfileSectionWidgets.sectionGap(),
            ProfileSectionWidgets.profileHeader(
              imageUrl: _chat.fullAvatar,
              title: _chat.name.isNotEmpty ? _chat.name : 'common.unknown_user'.tr,
              meta: _chat.toId.isNotEmpty ? 'ID: ${_chat.toId}' : null,
              // 整卡可点进用户资料（此前只有头像可点，且不易发现）
              onTap: _chat.toId.isNotEmpty
                  ? () => Get.toNamed(
                        '${Routes.HOME}${Routes.FRIEND_PROFILE}',
                        arguments: {'userId': _chat.toId},
                      )
                  : null,
            ),
            ProfileSectionWidgets.sectionGap(),
            ChatConversationSettings(
              chat: _chat,
              clearConfirmMessage: 'chat_info.clear_confirm'.tr,
            ),
            const SizedBox(height: AppSizes.spacing32),
          ],
        ),
      ),
    );
  }
}
