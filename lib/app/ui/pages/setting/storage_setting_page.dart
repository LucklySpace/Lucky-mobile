import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../widgets/dialog/app_dialog.dart';
import '../../widgets/icon/icon_font.dart';

/// 存储管理页面。
///
/// 这里只统计并清理应用专属临时目录。聊天数据库和用户下载的文件不属于“缓存”，
/// 因此不会被一键清理误删。
class StorageSettingPage extends StatefulWidget {
  const StorageSettingPage({super.key});

  @override
  State<StorageSettingPage> createState() => _StorageSettingPageState();
}

class _StorageSettingPageState extends State<StorageSettingPage> {
  int _cacheBytes = 0;
  bool _loading = true;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _refreshCacheSize();
  }

  Future<void> _refreshCacheSize() async {
    if (mounted) setState(() => _loading = true);
    try {
      final directory = await getTemporaryDirectory();
      final bytes = await _directorySize(directory);
      if (mounted) setState(() => _cacheBytes = bytes);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<int> _directorySize(Directory directory) async {
    if (!await directory.exists()) return 0;
    var total = 0;
    try {
      await for (final entity
          in directory.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } on FileSystemException {
            // 缓存可能正被图片/音视频组件轮转；跳过瞬时消失的文件即可。
          }
        }
      }
    } on FileSystemException {
      // 系统可能在扫描期间回收临时目录，下一次刷新会得到最终状态。
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('storage.title'.tr),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: Get.back,
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshCacheSize,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: AppSizes.spacing20),
          children: [
            _buildOverview(),
            const SizedBox(height: AppSizes.spacing24),
            _buildSection('storage.details'.tr, _buildCacheTile()),
            const SizedBox(height: AppSizes.spacing24),
            _buildSection('storage.quick_clean'.tr, _buildCleanTile()),
          ],
        ),
      ),
    );
  }

  Widget _buildOverview() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      padding: const EdgeInsets.all(AppSizes.spacing24),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(Icons.storage_rounded,
              size: 38, color: AppColors.primary.withValues(alpha: 0.9)),
          const SizedBox(height: AppSizes.spacing12),
          Text(
            'storage.cache_used'.tr,
            style: TextStyle(color: AppColors.themed.textSecondary),
          ),
          const SizedBox(height: AppSizes.spacing8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: _loading
                ? const SizedBox(
                    key: ValueKey('loading'),
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    _formatBytes(_cacheBytes),
                    key: ValueKey(_cacheBytes),
                    style: TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.bold,
                      color: AppColors.themed.textPrimary,
                    ),
                  ),
          ),
          const SizedBox(height: AppSizes.spacing8),
          Text(
            'storage.scope_hint'.tr,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppSizes.font12,
              color: AppColors.themed.textHint,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String title, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSizes.spacing20,
            0,
            AppSizes.spacing20,
            AppSizes.spacing8,
          ),
          child: Text(
            title,
            style: TextStyle(
              fontSize: AppSizes.font13,
              color: AppColors.themed.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        child,
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius12),
      ),
      child: child,
    );
  }

  Widget _buildCacheTile() {
    return _card(
      child: ListTile(
        leading: const Icon(Icons.cached_rounded, color: AppColors.primary),
        title: Text('storage.cache'.tr),
        subtitle: Text('storage.cache_detail'.tr),
        trailing: _loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                _formatBytes(_cacheBytes),
                style: TextStyle(
                  color: AppColors.themed.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
      ),
    );
  }

  Widget _buildCleanTile() {
    return _card(
      child: ListTile(
        enabled: !_loading && !_clearing,
        title: Text(
          'storage.clean_cache'.tr,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('storage.clean_desc'.tr),
        trailing: _clearing
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Iconfont.fromName('right'),
                size: 14, color: AppColors.themed.textHint),
        onTap: _showClearCacheDialog,
      ),
    );
  }

  Future<void> _showClearCacheDialog() async {
    if (_cacheBytes <= 0) {
      Get.snackbar('info'.tr, 'storage.no_cache'.tr,
          snackPosition: SnackPosition.BOTTOM);
      return;
    }

    final confirm = await AppDialog.confirm(
      title: 'storage.clean_title'.tr,
      content:
          'storage.clean_confirm'.trParams({'size': _formatBytes(_cacheBytes)}),
    );
    if (confirm) await _clearCache();
  }

  Future<void> _clearCache() async {
    setState(() => _clearing = true);
    try {
      final directory = await getTemporaryDirectory();
      if (await directory.exists()) {
        await for (final child
            in directory.list(recursive: false, followLinks: false)) {
          try {
            await child.delete(recursive: true);
          } on FileSystemException {
            // 正在使用的缓存保留；刷新后仍会如实计入，不谎报“0 B”。
          }
        }
      }
      await _refreshCacheSize();
      if (!mounted) return;
      Get.snackbar('info'.tr, 'storage.cleaned'.tr,
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kib = bytes / 1024;
    if (kib < 1024) return '${kib.toStringAsFixed(1)} KB';
    final mib = kib / 1024;
    if (mib < 1024) return '${mib.toStringAsFixed(1)} MB';
    return '${(mib / 1024).toStringAsFixed(2)} GB';
  }
}
