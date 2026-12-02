import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/device_controller.dart';
import '../../../controller/user_controller.dart';
import '../../../models/chats.dart';
import '../../widgets/chat/chat_item.dart';
import '../../widgets/icon/icon_font.dart';

/// 聊天主页面，显示会话列表并支持跳转到聊天详情
class ChatPage extends GetView<ChatController> {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(context),
      body: Column(
        children: [
          _buildDeviceBanner(),
          Expanded(
              child: Obx(() => _buildChatList(context, controller.chatList))),
        ],
      ),
    );
  }

  /// 「已登录 N 台其他设备」——对齐微信：仅当本机之外还有端在线时才出现。
  ///
  /// 常驻在列表上方而不随列表滚动：它是账号级状态，滚走了反而不易察觉。
  /// 设备清单是**在线态**（服务端读注册表），对端断线后这条会自动消失。
  Widget _buildDeviceBanner() {
    final deviceController = Get.find<DeviceController>();
    return Obx(() {
      final count = deviceController.otherDeviceCount;
      if (count <= 0) return const SizedBox.shrink();
      final colors = AppColors.themed;
      return InkWell(
        onTap: () => Get.toNamed('${Routes.HOME}${Routes.DEVICES}'),
        child: Container(
          color: colors.cardSurface,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSizes.spacing16, vertical: AppSizes.spacing12),
          child: Row(
            children: [
              Icon(Icons.devices_outlined, size: 20, color: colors.textHint),
              const SizedBox(width: AppSizes.spacing12),
              Expanded(
                child: Text(
                  'device.banner_others'.trParams({'count': '$count'}),
                  style: TextStyle(
                      fontSize: AppSizes.font14, color: colors.textSecondary),
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: colors.textHint),
            ],
          ),
        ),
      );
    });
  }

  /// 构建 AppBar，包含头像、用户名和操作按钮
  PreferredSizeWidget _buildAppBar(BuildContext context) {
    return AppBar(
      backgroundColor: AppColors.themed.cardSurface,
      elevation: 0,
      automaticallyImplyLeading: false,
      title: GetX<UserController>(
        builder: (userCtrl) {
          final userInfo = userCtrl.userInfo.value;
          final username = userInfo?.name ?? 'me.not_logged_in'.tr;
          final avatarUrl = userInfo?.avatar ?? '';

          return InkWell(
            onTap: () => Scaffold.of(context).openDrawer(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildAvatar(avatarUrl),
                const SizedBox(width: AppSizes.spacing12),
                Text(
                  username,
                  style: TextStyle(
                    color: AppColors.themed.textPrimary,
                    fontSize: AppSizes.font18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          );
        },
      ),
      actions: [
        IconButton(
          icon: Icon(Iconfont.search,
              color: AppColors.themed.textPrimary, size: 22),
          onPressed: () => controller.openSearch(),
        ),
        _buildPopupMenuButton(context),
        const SizedBox(width: AppSizes.spacing8),
      ],
    );
  }

  /// 构建头像
  Widget _buildAvatar(String avatarUrl) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: avatarUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: avatarUrl,
              width: 36,
              height: 36,
              fit: BoxFit.cover,
              // 36pt 头像按 3x 上限降采样解码（108px），避免全尺寸解码进内存
              memCacheWidth: 108,
              placeholder: (context, url) => Container(
                color: AppColors.themed.pageBackground,
                child: Icon(Iconfont.person,
                    size: 20, color: AppColors.themed.textHint),
              ),
              errorWidget: (context, url, error) => Container(
                color: AppColors.themed.pageBackground,
                child: Icon(Iconfont.person,
                    size: 20, color: AppColors.themed.textHint),
              ),
            )
          : Container(
              width: 36,
              height: 36,
              color: AppColors.themed.pageBackground,
              child: Icon(Iconfont.person,
                  size: 20, color: AppColors.themed.textHint),
            ),
    );
  }

  /// 构建弹出菜单按钮
  Widget _buildPopupMenuButton(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(Iconfont.add, color: AppColors.themed.textPrimary, size: 26),
      tooltip: 'chat.more_actions'.tr,
      elevation: 3,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius8),
      ),
      itemBuilder: (context) => [
        _buildPopupItem('create_group', Iconfont.add, 'chat.create_group'.tr),
        _buildPopupItem('scan', Iconfont.scan, 'scan.title'.tr),
        _buildPopupItem(
            'add_friend', Iconfont.addFriend, 'chat.add_friend_group'.tr),
      ],
      onSelected: controller.onMenuSelected,
    );
  }

  /// 构建单个弹出菜单项
  PopupMenuItem<String> _buildPopupItem(
      String value, IconData icon, String text) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: AppColors.themed.textPrimary),
          const SizedBox(width: AppSizes.spacing12),
          Text(text, style: const TextStyle(fontSize: AppSizes.font15)),
        ],
      ),
    );
  }

  /// 构建聊天列表
  Widget _buildChatList(BuildContext context, List<Chats> chatList) {
    if (chatList.isEmpty) {
      return _buildEmptyState();
    }

    final colors = AppColors.themed;

    return ListView.separated(
      // 平台自适应滚动手感：iOS 回弹、Android 边缘辉光。
      // 原本硬编码 BouncingScrollPhysics，等于在 Android 上强行套了一套 iOS 手感。
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: chatList.length,
      separatorBuilder: (context, index) => Divider(
        height: 1,
        indent: 72,
        color: colors.divider,
      ),
      itemBuilder: (context, index) {
        final chat = chatList[index];
        final isPinned = chat.isTop == 1;

        // 会话列表会因新消息/置顶而重排。没有 key 时 Flutter 按位置复用 Element，
        // 重排后条目内容与已复用的 Element 对不上，既浪费重建也可能闪烁。
        return RepaintBoundary(
          key: ValueKey(chat.chatId),
          child: InkWell(
            onTap: () => controller.changeCurrentChat(chat),
            child: Container(
              color: isPinned
                  ? ChatItem.pinnedListTileColor(colors)
                  : colors.cardSurface,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.spacing12,
                vertical: AppSizes.spacing4,
              ),
              child: ChatItem(chats: chat),
            ),
          ),
        );
      },
    );
  }

  /// 构建空状态提示
  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Iconfont.fromName('liaotian'),
              size: 80,
              color: AppColors.themed.textHint.withValues(alpha: 0.3)),
          const SizedBox(height: AppSizes.spacing16),
          Text(
            'chat.no_records'.tr,
            style: TextStyle(
              fontSize: AppSizes.font16,
              color: AppColors.themed.textHint,
            ),
          ),
        ],
      ),
    );
  }
}
