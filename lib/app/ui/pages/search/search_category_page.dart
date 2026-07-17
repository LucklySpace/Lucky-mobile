import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../../utils/i18n_util.dart';
import '../../../controller/search_controller.dart' as search_ctrl;
import '../../../models/friend.dart';
import '../../../models/message_search_result.dart';
import '../../widgets/text/highlighted_text.dart';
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
          onPressed: Get.back,
        ),
      ),
      body: Obx(() {
        final items = _itemsForCategory(category);
        if (items.isEmpty) {
          return Center(
            child: Text('search.empty'.tr,
                style: TextStyle(color: AppColors.themed.textHint)),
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
            if (item is MessageSearchResult) {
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
      case 'single_chats':
        return controller.singleChatResults.toList();
      case 'group_chats':
        return controller.groupChatResults.toList();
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

  Widget _buildMessageResultItem(MessageSearchResult result) {
    final keyword = controller.currentKeyword.value;
    return ListTile(
      leading: _buildAvatar(result.fullAvatar, Iconfont.message),
      title: Text(result.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      // 与总览页同口径：命中 1 条显示消息摘要并高亮，多条显示「共 N 条相关聊天记录」
      subtitle: result.isSingleHit
          ? HighlightedText(
              text: result.previewText,
              keyword: keyword,
              maxLines: 1,
              style: TextStyle(
                  color: AppColors.themed.textHint, fontSize: AppSizes.font13),
            )
          : Text(
              I18n.t('search.related_records')
                  .replaceFirst('{count}', '${result.matchCount}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: AppColors.themed.textHint, fontSize: AppSizes.font13),
            ),
      onTap: () => Get.toNamed(
        '${Routes.HOME}${Routes.CHAT_MESSAGE_SEARCH}',
        arguments: {
          'result': result,
          'keyword': controller.currentKeyword.value,
        },
      ),
    );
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
