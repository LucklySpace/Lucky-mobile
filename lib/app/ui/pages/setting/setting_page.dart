import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../services/client_config_store.dart';
import '../../widgets/icon/icon_font.dart';

/// 设置页面
///
/// 特性：
/// - 分组展示各种设置选项
/// - 统一的图标与列表样式
/// - 简洁大方的布局
class SettingPage extends StatelessWidget {
  const SettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(),
      body: ListView(
        children: [
          const SizedBox(height: AppSizes.spacing12),

          // 设置项分组
          ..._buildSettingGroups(),

          const SizedBox(height: AppSizes.spacing32),
        ],
      ),
    );
  }

  /// 构建 AppBar
  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text('settings.title'.tr),
      centerTitle: true,
      backgroundColor: AppColors.themed.cardSurface,
      elevation: 0,
      leading: IconButton(
        icon: Icon(Icons.arrow_back_ios_new,
            color: AppColors.themed.textPrimary, size: 20),
        onPressed: Get.back,
      ),
    );
  }

  /// 构建所有设置分组
  List<Widget> _buildSettingGroups() {
    return [
      _buildSettingGroup('settings.account_title'.tr, [
        _SettingItemData(
          title: 'settings.profile'.tr,
          route: '${Routes.HOME}${Routes.USER_PROFILE}',
        ),
        _SettingItemData(
          title: 'settings.account_security'.tr,
          route: '${Routes.HOME}${Routes.SETTING}/security',
        ),
        // 账号限制/申诉入口：受服务端 appeal 开关 gate 显隐
        if (ClientConfigStore.getBool('im.risk.appeal.enabled', true))
          _SettingItemData(
            title: 'risk.my_punishments'.tr,
            route: '${Routes.HOME}${Routes.SETTING}/punishments',
          ),
      ]),
      _buildSettingGroup('settings.general_title'.tr, [
        _SettingItemData(
          title: 'settings.notification_title'.tr,
          route: '${Routes.HOME}${Routes.SETTING}/notification',
        ),
        _SettingItemData(
          title: 'settings.language_title'.tr,
          route: '${Routes.HOME}${Routes.SETTING}/language',
        ),
        _SettingItemData(
          title: 'settings.storage'.tr,
          route: '${Routes.HOME}${Routes.SETTING}/storage',
        ),
      ]),
      _buildSettingGroup('settings.about_title'.tr, [
        _SettingItemData(
          title: 'settings.about_us'.tr,
          route: '${Routes.HOME}${Routes.SETTING}/about',
        ),
        _SettingItemData(
          title: 'settings.check_update_title'.tr,
          route: '${Routes.HOME}${Routes.SETTING}/update',
        ),
      ]),
    ];
  }

  /// 构建单个设置分组
  Widget _buildSettingGroup(String title, List<_SettingItemData> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSizes.spacing20,
              AppSizes.spacing16, AppSizes.spacing20, AppSizes.spacing8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: AppSizes.font13,
              color: AppColors.themed.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Container(
          color: AppColors.themed.cardSurface,
          child: Column(
            children: items.asMap().entries.map((entry) {
              final index = entry.key;
              final item = entry.value;
              return Column(
                children: [
                  _buildSettingTile(item),
                  if (index < items.length - 1)
                    Divider(
                        height: 1, indent: 20, color: AppColors.themed.divider),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  /// 构建单个设置项 ListTile
  Widget _buildSettingTile(_SettingItemData item) {
    return InkWell(
      onTap: item.route != null ? () => Get.toNamed(item.route!) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.spacing20, vertical: AppSizes.spacing16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                item.title,
                style: TextStyle(
                  fontSize: AppSizes.font16,
                  color: AppColors.themed.textPrimary,
                ),
              ),
            ),
            Icon(Iconfont.fromName('right'),
                size: 14, color: AppColors.themed.textHint),
          ],
        ),
      ),
    );
  }
}

/// 内部使用的设置项数据类
class _SettingItemData {
  final String title;
  final String? route;

  const _SettingItemData({
    required this.title,
    this.route,
  });
}
