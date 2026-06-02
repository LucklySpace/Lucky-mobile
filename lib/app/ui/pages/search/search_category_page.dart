import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../constants/app_message.dart';
import '../../../../routes/app_routes.dart';
import '../../../../utils/i18n_util.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/search_controller.dart' as search_ctrl;
import '../../../models/chats.dart';
import '../../../models/friend.dart';
import '../../../models/search_message_result.dart';
import '../../widgets/icon/icon_font.dart';

/// 搜索分类完整结果页
class SearchCategoryPage extends GetView<search_ctrl.SearchController> {
  const SearchCategoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    final title = args['title']?.toString() ?? '';
    final category = args['category']?.toString() ?? 'contacts';

    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text(title),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: () => Get.back(),
        ),
      ),
      body: Obx(() {
        final items = _itemsForCategory(category);
        if (items.isEmpty) {
          return Center(
            child: Text('暂无结果', style: TextStyle(color: AppColors.themed.textHint)),
          );
        }
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            indent: 76,
            color: AppColors.themed.divider,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            if (item is Friend) return _buildContactItem(item);
            if (item is Chats) return _buildGroupItem(item);
            if (item is SearchMessageResult) {
              return _buildMessageResultItem(item);
            }
            return const SizedBox.shrink();
          },
        );
      }),
    );
  }

  List<dynamic> _itemsForCategory(String category) {
    switch (category) {
      case 'groups':
        return controller.groupResults.toList();
      case 'messages':
        return controller.messageResults.toList();
      case 'contacts':
      default:
        return controller.contactResults.toList();
    }
  }

  Widget _buildContactItem(Friend friend) {
    return ListTile(
      leading: _buildAvatar(friend.fullAvatar, Iconfont.person),
      title: Text(friend.name),
      onTap: () {
        Get.toNamed('${Routes.HOME}${Routes.FRIEND_PROFILE}',
            arguments: {'userId': friend.friendId});
      },
    );
  }

  Widget _buildGroupItem(Chats chat) {
    return ListTile(
      leading: _buildAvatar(chat.fullAvatar, Iconfont.contacts),
      title: Text(chat.name),
      onTap: () => Get.find<ChatController>().changeCurrentChat(chat),
    );
  }

  Widget _buildMessageResultItem(SearchMessageResult result) {
    return ListTile(
      leading: _buildAvatar(result.fullAvatar, Iconfont.message),
      title: Text(result.name),
      subtitle: Text(
        '${result.messageCount} ${I18n.t('search.related_records')}',
      ),
      onTap: () => _openChatForResult(result),
    );
  }

  Future<void> _openChatForResult(SearchMessageResult result) async {
    final chatCtrl = Get.find<ChatController>();
    final chatType = result.isGroup
        ? MessageType.groupMessage.code
        : MessageType.singleMessage.code;

    final existing = chatCtrl.chatList.where(
      (c) => c.toId == result.id && c.chatType == chatType,
    );
    if (existing.isNotEmpty) {
      await chatCtrl.changeCurrentChat(existing.first);
      return;
    }

    if (result.isGroup) {
      await chatCtrl.openGroupChat(
        result.id,
        name: result.name,
        avatar: result.avatar,
      );
    } else {
      await chatCtrl.fetchChats();
      final created = chatCtrl.chatList.where(
        (c) => c.toId == result.id && c.chatType == chatType,
      );
      if (created.isNotEmpty) {
        await chatCtrl.changeCurrentChat(created.first);
      }
    }
  }

  Widget _buildAvatar(String url, IconData fallback) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: Container(
        width: 44,
        height: 44,
        color: AppColors.themed.pageBackground,
        child: url.isNotEmpty
            ? CachedNetworkImage(imageUrl: url, fit: BoxFit.cover)
            : Icon(fallback, color: AppColors.themed.textHint),
      ),
    );
  }
}
