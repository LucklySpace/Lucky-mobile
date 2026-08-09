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

/// 搜索页面
///
/// 提供全局搜索功能，支持搜索联系人、群组和聊天记录。
/// 模仿微信搜索体验：
/// - 实时搜索及关键词高亮
/// - 分类展示结果
/// - 历史记录管理
class SearchPage extends GetView<search_ctrl.SearchController> {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final searchTextController = TextEditingController();

    // 同步搜索关键字到输入框
    ever(controller.currentKeyword, (String keyword) {
      if (searchTextController.text != keyword) {
        searchTextController.text = keyword;
        searchTextController.selection = TextSelection.fromPosition(
          TextPosition(offset: keyword.length),
        );
      }
    });

    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(searchTextController),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: _buildBody(searchTextController),
      ),
    );
  }

  /// 构建顶部 AppBar
  PreferredSizeWidget _buildAppBar(TextEditingController searchTextController) {
    return AppBar(
      backgroundColor: AppColors.themed.cardSurface,
      elevation: 0,
      automaticallyImplyLeading: false,
      titleSpacing: 0,
      title: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing12),
        child: Row(
          children: [
            Expanded(child: _buildSearchField(searchTextController)),
            _buildCancelButton(),
          ],
        ),
      ),
    );
  }

  /// 构建搜索输入框
  Widget _buildSearchField(TextEditingController searchTextController) {
    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: AppColors.themed.pageBackground,
        borderRadius: BorderRadius.circular(AppSizes.radius8),
      ),
      child: TextField(
        controller: searchTextController,
        autofocus: true,
        textAlignVertical: TextAlignVertical.center,
        onChanged: (value) => controller.performSearch(value),
        onSubmitted: (value) => controller.searchNow(value),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: I18n.t('search.placeholder'),
          hintStyle: TextStyle(
              color: AppColors.themed.textHint, fontSize: AppSizes.font14),
          border: InputBorder.none,
          isDense: true,
          prefixIcon:
              Icon(Iconfont.search, color: AppColors.themed.textHint, size: 18),
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          suffixIcon: Obx(() => controller.currentKeyword.isEmpty
              ? const SizedBox()
              : IconButton(
                  icon: Icon(Icons.cancel,
                      color: AppColors.themed.textHint, size: 18),
                  onPressed: () {
                    searchTextController.clear();
                    controller.clearResults();
                  },
                )),
        ),
        style: TextStyle(
            fontSize: AppSizes.font16, color: AppColors.themed.textPrimary),
      ),
    );
  }

  /// 构建取消按钮
  Widget _buildCancelButton() {
    return TextButton(
      onPressed: Get.back,
      child: Text(
        I18n.t('cancel'),
        style: const TextStyle(
            color: AppColors.primary,
            fontSize: AppSizes.font16,
            fontWeight: FontWeight.w500),
      ),
    );
  }

  /// 构建页面主体
  Widget _buildBody(TextEditingController searchTextController) {
    return Obx(() {
      if (controller.isSearching.value &&
          controller.currentKeyword.isNotEmpty) {
        return const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        );
      }

      if (controller.currentKeyword.isEmpty) {
        return _buildSearchHistory(searchTextController);
      }

      if (!controller.hasResults) {
        return _buildEmptyState();
      }

      return _buildSearchResults();
    });
  }

  /// 构建搜索结果列表
  Widget _buildSearchResults() {
    return ListView(
      children: [
        if (controller.contactResults.isNotEmpty)
          _buildSection(
            title: I18n.t('search.contacts'),
            category: 'contacts',
            items: controller.contactResults,
            itemBuilder: (friend) => _buildContactItem(friend as Friend),
          ),
        if (controller.singleChatResults.isNotEmpty)
          _buildSection(
            title: I18n.t('search.single_chats'),
            category: 'single_chats',
            items: controller.singleChatResults,
            itemBuilder: (result) =>
                _buildMessageResultItem(result as MessageSearchResult),
          ),
        if (controller.groupChatResults.isNotEmpty)
          _buildSection(
            title: I18n.t('search.group_chats'),
            category: 'group_chats',
            items: controller.groupChatResults,
            itemBuilder: (result) =>
                _buildMessageResultItem(result as MessageSearchResult),
          ),
        const SizedBox(height: AppSizes.spacing32),
      ],
    );
  }

  /// 构建分类列表节
  Widget _buildSection({
    required String title,
    required String category,
    required List items,
    required Widget Function(dynamic) itemBuilder,
  }) {
    // 用控制器里的常量而不是字面量 3：此前两处各写各的，改常量不会有任何效果
    const limit = search_ctrl.SearchController.overviewSectionLimit;
    final bool showMore = items.length > limit;
    final displayItems = showMore ? items.take(limit).toList() : items;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(
              AppSizes.spacing16, 16, AppSizes.spacing16, 8),
          child: Text(
            title,
            style: TextStyle(
              color: AppColors.themed.textSecondary,
              fontSize: AppSizes.font13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Container(
          color: AppColors.themed.cardSurface,
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: displayItems.length,
            separatorBuilder: (_, __) =>
                Divider(height: 1, indent: 76, color: AppColors.themed.divider),
            itemBuilder: (context, index) => itemBuilder(displayItems[index]),
          ),
        ),
        if (showMore)
          InkWell(
            // SearchCategoryPage 早就写好了，只是一直没人跳转过去
            onTap: () => Get.toNamed(
              '${Routes.HOME}${Routes.SEARCH_CATEGORY}',
              arguments: {'title': title, 'category': category},
            ),
            child: Container(
              height: 48,
              color: AppColors.themed.cardSurface,
              padding:
                  const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
              child: Row(
                children: [
                  const Icon(Iconfont.search,
                      size: 14, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Text(
                    '${I18n.t('search.more')} $title',
                    style: const TextStyle(
                        color: AppColors.primary, fontSize: AppSizes.font14),
                  ),
                  const Spacer(),
                  Icon(Iconfont.fromName('right'),
                      size: 14, color: AppColors.themed.textHint),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// 联系人条目（对齐微信）。
  ///
  /// 标题**备注优先**，与通讯录各处的展示一致。副标题的职责是交代**「为什么匹配」**：
  /// 搜索覆盖 备注/昵称/账号 三个字段（见 `FriendDao.searchFriends`），命中的字段若没被
  /// 标题体现出来，用户就会看到一条「凭什么搜出来」的结果——所以此时把命中来源补在副标题。
  Widget _buildContactItem(Friend friend) {
    final keyword = controller.currentKeyword.value.toLowerCase();
    final remark = friend.remark ?? '';
    final title = remark.isNotEmpty ? remark : friend.name;

    bool hit(String v) =>
        keyword.isNotEmpty && v.toLowerCase().contains(keyword);

    // 标题已体现命中就不重复；否则按「昵称 > 账号」交代来源
    String? reason;
    if (!hit(title)) {
      if (hit(friend.name)) {
        reason = '${'search.nickname'.tr}: ${friend.name}';
      } else if (hit(friend.friendId)) {
        reason = 'ID: ${friend.friendId}';
      }
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing16, vertical: 4),
      leading: _buildAvatar(friend.fullAvatar, Iconfont.person),
      title: _buildHighlightedText(title),
      subtitle: reason == null
          ? null
          : _buildHighlightedText(reason, isSubtitle: true),
      onTap: () {
        Get.toNamed('${Routes.HOME}${Routes.FRIEND_PROFILE}',
            arguments: {'userId': friend.friendId});
      },
    );
  }

  /// 构建群组搜索结果项
  /// 构建消息搜索结果项
  /// 聊天记录结果条目（对齐微信）。
  ///
  /// 命中 **1 条**时副标题直接显示那条消息的正文并高亮关键词；
  /// 命中 **多条**时显示「共 N 条相关聊天记录」——N 来自 SQL 的 COUNT(*)，
  /// 不需要把命中消息读进内存（某些会话命中上万条）。
  Widget _buildMessageResultItem(MessageSearchResult result) {
    final keyword = controller.currentKeyword.value;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing16, vertical: 4),
      leading: _buildAvatar(result.fullAvatar, Iconfont.message),
      title: Text(
        result.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            color: AppColors.themed.textPrimary,
            fontSize: AppSizes.font16,
            fontWeight: FontWeight.w500),
      ),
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
      trailing: Icon(Iconfont.fromName('right'),
          size: 14, color: AppColors.themed.textHint),
      onTap: () => Get.toNamed(
        '${Routes.HOME}${Routes.CHAT_MESSAGE_SEARCH}',
        arguments: {
          'result': result,
          'keyword': keyword,
        },
      ),
    );
  }

  /// 构建头像
  Widget _buildAvatar(String url, IconData fallback) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: Container(
        width: 44,
        height: 44,
        color: AppColors.themed.pageBackground,
        child: url.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    Icon(fallback, color: AppColors.themed.textHint, size: 24),
                errorWidget: (_, __, ___) =>
                    Icon(fallback, color: AppColors.themed.textHint, size: 24),
              )
            : Icon(fallback, color: AppColors.themed.textHint, size: 24),
      ),
    );
  }

  /// 构建关键词高亮的文本
  Widget _buildHighlightedText(String text, {bool isSubtitle = false}) {
    final keyword = controller.currentKeyword.value;
    final style = TextStyle(
      color:
          isSubtitle ? AppColors.themed.textHint : AppColors.themed.textPrimary,
      fontSize: isSubtitle ? AppSizes.font13 : AppSizes.font16,
      fontWeight: isSubtitle ? FontWeight.normal : FontWeight.w600,
    );

    if (keyword.isEmpty ||
        !text.toLowerCase().contains(keyword.toLowerCase())) {
      return Text(text, style: style);
    }

    final List<TextSpan> spans = [];
    final lowerText = text.toLowerCase();
    final lowerKeyword = keyword.toLowerCase();

    int start = 0;
    int index = lowerText.indexOf(lowerKeyword);

    while (index != -1) {
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }
      spans.add(TextSpan(
        text: text.substring(index, index + keyword.length),
        style: const TextStyle(
            color: AppColors.primary, fontWeight: FontWeight.bold),
      ));
      start = index + keyword.length;
      index = lowerText.indexOf(lowerKeyword, start);
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }

    return RichText(
      text: TextSpan(
        style: style,
        children: spans,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// 构建空状态
  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Iconfont.fromName('71shibai'),
              size: 70,
              color: AppColors.themed.textHint.withValues(alpha: 0.5)),
          const SizedBox(height: AppSizes.spacing16),
          Text(
            I18n.t('search.no_result'),
            style: TextStyle(
                color: AppColors.themed.textHint, fontSize: AppSizes.font15),
          ),
        ],
      ),
    );
  }

  /// 构建搜索历史
  Widget _buildSearchHistory(TextEditingController searchTextController) {
    return Obx(() {
      if (controller.searchHistory.isEmpty) {
        return const SizedBox();
      }
      return ListView(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.spacing16, vertical: AppSizes.spacing20),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                I18n.t('search.history'),
                style: TextStyle(
                  fontSize: AppSizes.font15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.themed.textPrimary,
                ),
              ),
              GestureDetector(
                onTap: controller.clearSearchHistory,
                child: Icon(Icons.delete_outline,
                    size: 20, color: AppColors.themed.textHint),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.spacing16),
          Wrap(
            spacing: AppSizes.spacing10,
            runSpacing: AppSizes.spacing10,
            children: controller.searchHistory.map((keyword) {
              return GestureDetector(
                onTap: () => controller.searchNow(keyword),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.themed.cardSurface,
                    borderRadius: BorderRadius.circular(AppSizes.radius20),
                    border: Border.all(color: AppColors.themed.divider),
                  ),
                  child: Text(
                    keyword,
                    style: TextStyle(
                        fontSize: AppSizes.font14,
                        color: AppColors.themed.textSecondary),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      );
    });
  }
}
