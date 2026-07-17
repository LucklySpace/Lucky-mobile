import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../widgets/dialog/app_dialog.dart';
import '../../widgets/icon/icon_font.dart';

/// 存储管理页面
class StorageSettingPage extends StatefulWidget {
  const StorageSettingPage({super.key});

  @override
  State<StorageSettingPage> createState() => _StorageSettingPageState();
}

class _StorageSettingPageState extends State<StorageSettingPage> {
  // 存储使用情况（模拟数据）
  final List<Map<String, dynamic>> _storageItems = [
    {
      'title': 'storage.images'.tr,
      'size': 128.5,
    },
    {
      'title': 'storage.videos'.tr,
      'size': 256.8,
    },
    {
      'title': 'storage.voice'.tr,
      'size': 45.2,
    },
    {
      'title': 'storage.files'.tr,
      'size': 89.6,
    },
    {
      'title': 'storage.cache'.tr,
      'size': 156.3,
    },
  ];

  double get _totalUsage =>
      _storageItems.map((e) => e['size'] as double).reduce((a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(),
      body: ListView(
        children: [
          const SizedBox(height: AppSizes.spacing20),

          // 存储概览卡片
          _buildStorageOverview(),

          const SizedBox(height: AppSizes.spacing24),

          // 存储详情列表
          _buildSection('storage.details'.tr, [
            _buildStorageDetails(),
          ]),

          const SizedBox(height: AppSizes.spacing24),

          // 清理操作
          _buildSection('storage.quick_clean'.tr, [
            _buildActionTile('storage.clean_cache'.tr, 'storage.clean_desc'.tr,
                _showClearCacheDialog),
          ]),

          const SizedBox(height: AppSizes.spacing32),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text('storage.title'.tr),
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

  /// 构建设置分组
  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSizes.spacing20, 0, AppSizes.spacing20, AppSizes.spacing8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: AppSizes.font13,
              color: AppColors.themed.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        ...children,
      ],
    );
  }

  /// 构建存储概览卡片
  Widget _buildStorageOverview() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      padding: const EdgeInsets.all(AppSizes.spacing24),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            'storage.used'.tr,
            style: TextStyle(
              fontSize: AppSizes.font14,
              color: AppColors.themed.textSecondary,
            ),
          ),
          const SizedBox(height: AppSizes.spacing12),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: _totalUsage.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    color: AppColors.themed.textPrimary,
                  ),
                ),
                TextSpan(
                  text: ' MB',
                  style: TextStyle(
                    fontSize: AppSizes.font16,
                    color: AppColors.themed.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSizes.spacing24),
          // 进度条
          Stack(
            children: [
              Container(
                height: 12,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.themed.pageBackground,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              FractionallySizedBox(
                widthFactor: 0.35, // 假设总空间为 1000MB
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.primary, Color(0xFF64B5F6)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.spacing12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'storage.used_percent'.trArgs(['35%']),
                style: TextStyle(
                  fontSize: AppSizes.font12,
                  color: AppColors.themed.textSecondary,
                ),
              ),
              Text(
                'storage.available'.trArgs(['643.2 MB', '1000 MB']),
                style: TextStyle(
                  fontSize: AppSizes.font12,
                  color: AppColors.themed.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 构建存储详情列表
  Widget _buildStorageDetails() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius12),
      ),
      child: Column(
        children: _storageItems.asMap().entries.map((entry) {
          final index = entry.key;
          final item = entry.value;
          return Column(
            children: [
              _buildStorageItem(item),
              if (index < _storageItems.length - 1)
                Divider(height: 1, indent: 20, color: AppColors.themed.divider),
            ],
          );
        }).toList(),
      ),
    );
  }

  /// 构建单个存储项
  Widget _buildStorageItem(Map<String, dynamic> item) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing16,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              item['title'],
              style: TextStyle(
                fontSize: AppSizes.font16,
                color: AppColors.themed.textPrimary,
              ),
            ),
          ),
          Text(
            '${(item['size'] as double).toStringAsFixed(1)} MB',
            style: TextStyle(
              fontSize: AppSizes.font14,
              color: AppColors.themed.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  /// 构建操作项
  Widget _buildActionTile(String title, String subtitle, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius12),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSizes.radius12),
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.spacing16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: AppSizes.font16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.themed.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: AppSizes.font12,
                        color: AppColors.themed.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Iconfont.fromName('right'),
                  size: 14, color: AppColors.themed.textHint),
            ],
          ),
        ),
      ),
    );
  }

  /// 显示清理缓存对话框
  Future<void> _showClearCacheDialog() async {
    final cacheItem =
        _storageItems.firstWhere((e) => e['title'] == 'storage.cache'.tr);
    final cacheSize = cacheItem['size'] as double;

    if (cacheSize <= 0) {
      Get.snackbar('info'.tr, 'storage.no_cache'.tr,
          snackPosition: SnackPosition.BOTTOM);
      return;
    }

    final confirm = await AppDialog.confirm(
      title: 'storage.clean_title'.tr,
      content: 'storage.clean_confirm'
          .trParams({'size': '${cacheSize.toStringAsFixed(1)} MB'}),
    );
    if (confirm) _clearCache();
  }

  /// 清理缓存
  void _clearCache() {
    setState(() {
      for (var item in _storageItems) {
        if (item['title'] == 'storage.cache'.tr) {
          item['size'] = 0.0;
        }
      }
    });

    Get.snackbar(
      'info'.tr,
      'storage.cleaned'.tr,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: AppColors.themed.cardSurface.withValues(alpha: 0.9),
      colorText: AppColors.themed.textPrimary,
    );
  }
}
