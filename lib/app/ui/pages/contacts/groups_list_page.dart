import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/contact_controller.dart';
import '../../widgets/contacts/user_avatar_name.dart';
import '../../widgets/icon/icon_font.dart';

/// 群聊列表页
class GroupsListPage extends GetView<ContactController> {
  const GroupsListPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('group.title'.tr),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: Get.back,
        ),
        actions: [
          IconButton(
            icon: Icon(Iconfont.add, color: AppColors.themed.textPrimary, size: 22),
            onPressed: () => Get.toNamed('${Routes.HOME}${Routes.CREATE_GROUP}'),
          ),
          const SizedBox(width: AppSizes.spacing8),
        ],
      ),
      body: Obx(() {
        if (controller.isLoading.value && controller.groupsList.isEmpty) {
          return const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          );
        }

        if (controller.groupsList.isEmpty) {
          return RefreshIndicator(
            onRefresh: controller.fetchGroups,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 120),
                Center(
                  child: Text('group.empty'.tr,
                      style: TextStyle(color: AppColors.themed.textHint)),
                ),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: controller.fetchGroups,
          color: AppColors.primary,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: controller.groupsList.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              indent: 60,
              color: AppColors.themed.divider,
            ),
            itemBuilder: (context, index) {
              final group = controller.groupsList[index];
              final avatar = AppConfig.getFullUrl(group.groupAvatar);
              return Container(
                color: AppColors.themed.cardSurface,
                child: UserAvatarName(
                  avatar: avatar,
                  name: group.groupName,
                  onTap: () async {
                    await Get.find<ChatController>().openGroupChat(
                      group.groupId,
                      name: group.groupName,
                      avatar: group.groupAvatar,
                    );
                  },
                ),
              );
            },
          ),
        );
      }),
    );
  }
}
