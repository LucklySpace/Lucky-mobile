import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../utils/installation_identity.dart';
import '../../../api/api_service.dart';
import '../../../models/release_info.dart';
import '../../widgets/icon/icon_font.dart';

/// 移动端更新页。版本决策、渠道和灰度均由 lucky-cloud Release API 统一处理。
class UpdatePage extends StatefulWidget {
  const UpdatePage({super.key});

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  bool _isChecking = false;
  bool _hasChecked = false;
  String? _error;
  ReleaseInfo? _release;
  String _currentVersion = AppConfig.appVersion;
  int _currentBuildNumber = 0;

  bool get _hasUpdate => _release != null;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _currentVersion = info.version;
        _currentBuildNumber = int.tryParse(info.buildNumber) ?? 0;
      });
    } catch (_) {
      // 平台插件不可用时使用 pubspec 对齐的 AppConfig 兜底，不阻断页面。
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(),
      body: ListView(
        children: [
          const SizedBox(height: AppSizes.spacing20),
          _buildAppInfoCard(),
          const SizedBox(height: AppSizes.spacing24),
          _buildSettingGroup('update.settings'.tr, [_buildCheckUpdateItem()]),
          if (_hasUpdate) ...[
            const SizedBox(height: AppSizes.spacing24),
            _buildUpdateInfo(),
          ],
          const SizedBox(height: AppSizes.spacing32),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() => AppBar(
        title: Text('update.check'.tr),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: Get.back,
        ),
      );

  Widget _buildAppInfoCard() {
    final isError = _error != null;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing20),
      padding: const EdgeInsets.all(AppSizes.spacing24),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius16),
        boxShadow: const [
          BoxShadow(
              color: Color(0x05000000), blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSizes.spacing4),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(AppSizes.radius20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSizes.radius16),
              child: Image.asset(
                'assets/logo/app_icon.png',
                width: 80,
                height: 80,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.primary, Color(0xFF64B5F6)],
                    ),
                    borderRadius: BorderRadius.circular(AppSizes.radius16),
                  ),
                  child: const Icon(Icons.chat_bubble_rounded,
                      size: 40, color: AppColors.white),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSizes.spacing16),
          Text(
            AppConfig.appName,
            style: TextStyle(
              fontSize: AppSizes.font20,
              fontWeight: FontWeight.bold,
              color: AppColors.themed.textPrimary,
            ),
          ),
          const SizedBox(height: AppSizes.spacing4),
          Text(
            'update.current_version'.trParams({'version': _currentVersion}),
            style: TextStyle(
                fontSize: AppSizes.font14,
                color: AppColors.themed.textSecondary),
          ),
          const SizedBox(height: AppSizes.spacing12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: (_hasUpdate || isError)
                  ? AppColors.error.withValues(alpha: 0.1)
                  : AppColors.themed.pageBackground,
              borderRadius: BorderRadius.circular(AppSizes.radius20),
            ),
            child: Text(
              _statusText(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppSizes.font12,
                color: (_hasUpdate || isError)
                    ? AppColors.error
                    : AppColors.themed.textSecondary,
                fontWeight: _hasUpdate ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusText() {
    if (_isChecking) return 'update.checking'.tr;
    if (_error != null) return 'update.check_failed'.tr;
    if (_release != null) {
      return 'update.found'.trParams({'version': _release!.version});
    }
    return _hasChecked ? 'update.latest'.tr : 'update.not_checked'.tr;
  }

  Widget _buildCheckUpdateItem() => InkWell(
        onTap: _isChecking ? null : _checkUpdate,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSizes.spacing16, vertical: AppSizes.spacing16),
          child: Row(
            children: [
              Expanded(
                child: Text('update.check'.tr,
                    style: TextStyle(
                        fontSize: AppSizes.font16,
                        color: AppColors.themed.textPrimary)),
              ),
              if (_isChecking)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(AppColors.primary)),
                )
              else
                Icon(Iconfont.fromName('right'),
                    size: 14, color: AppColors.themed.textHint),
            ],
          ),
        ),
      );

  Widget _buildUpdateInfo() {
    final release = _release!;
    final notes = (release.notes ?? '')
        .split('\n')
        .map((line) => line.trim().replaceFirst(RegExp(r'^[-*]\s*'), ''))
        .where((line) => line.isNotEmpty)
        .toList();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      padding: const EdgeInsets.all(AppSizes.spacing24),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _badge('NEW', AppColors.primary),
              if (release.forceUpdate) ...[
                const SizedBox(width: AppSizes.spacing8),
                _badge('update.required'.tr, AppColors.error),
              ],
              const Spacer(),
              if (release.asset.size != null)
                Text(_formatBytes(release.asset.size!),
                    style: TextStyle(
                        fontSize: AppSizes.font14,
                        color: AppColors.themed.textSecondary)),
            ],
          ),
          const SizedBox(height: AppSizes.spacing12),
          Text(
            'update.version'.trParams({'version': release.version}),
            style: TextStyle(
                fontSize: AppSizes.font18,
                fontWeight: FontWeight.bold,
                color: AppColors.themed.textPrimary),
          ),
          if (release.fullPackageRequired) ...[
            const SizedBox(height: AppSizes.spacing8),
            Text('update.full_package'.tr,
                style: const TextStyle(
                    color: AppColors.error, fontWeight: FontWeight.w500)),
          ],
          const SizedBox(height: AppSizes.spacing20),
          Text('update.changelog'.tr,
              style: TextStyle(
                  fontSize: AppSizes.font15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.themed.textPrimary)),
          const SizedBox(height: AppSizes.spacing12),
          if (notes.isEmpty)
            Text('-', style: TextStyle(color: AppColors.themed.textSecondary))
          else
            ...notes.map(_buildNote),
          const SizedBox(height: AppSizes.spacing24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: _downloadUpdate,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSizes.radius24)),
              ),
              child: Text('update.download'.tr,
                  style: const TextStyle(
                      fontSize: AppSizes.font16, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _badge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(AppSizes.radius4)),
        child: Text(label,
            style: const TextStyle(
                color: AppColors.white,
                fontSize: 10,
                fontWeight: FontWeight.bold)),
      );

  Widget _buildNote(String note) => Padding(
        padding: const EdgeInsets.only(bottom: AppSizes.spacing8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            margin: const EdgeInsets.only(top: 8, right: 10),
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
                color: AppColors.primary, shape: BoxShape.circle),
          ),
          Expanded(
              child: Text(note,
                  style: TextStyle(
                      fontSize: AppSizes.font14,
                      color: AppColors.themed.textSecondary,
                      height: 1.6))),
        ]),
      );

  Widget _buildSettingGroup(String title, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSizes.spacing20, 0, AppSizes.spacing20, AppSizes.spacing8),
            child: Text(title,
                style: TextStyle(
                    fontSize: AppSizes.font13,
                    color: AppColors.themed.textSecondary,
                    fontWeight: FontWeight.w500)),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
            decoration: BoxDecoration(
                color: AppColors.themed.cardSurface,
                borderRadius: BorderRadius.circular(AppSizes.radius12)),
            child: Column(children: children),
          ),
        ],
      );

  Future<void> _checkUpdate() async {
    setState(() {
      _isChecking = true;
      _error = null;
    });
    final platform = Platform.isIOS ? 'ios' : 'android';
    final packageType = AppConfig.releaseVariant == 'store'
        ? null
        : Platform.isIOS
            ? 'ipa'
            : 'apk';
    final result = await ApiService.to.checkRelease(
      currentVersion: _currentVersion,
      currentBuildNumber: _currentBuildNumber,
      platform: platform,
      arch: _releaseArch(),
      packageType: packageType,
      variant: AppConfig.releaseVariant,
      channel: AppConfig.releaseChannel,
      deviceId: InstallationIdentity.value,
    );
    if (!mounted) return;
    setState(() {
      _isChecking = false;
      _hasChecked = true;
      if (result.isSuccess) {
        _release = result.data;
        _error = null;
      } else {
        _release = null;
        _error = result.message;
      }
    });
    if (!result.isSuccess) {
      Get.snackbar('info'.tr, 'update.check_failed'.tr,
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  Future<void> _downloadUpdate() async {
    final rawUrl = _release?.asset.downloadUrl.trim() ?? '';
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      _showOpenFailed();
      return;
    }
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) _showOpenFailed();
    } catch (_) {
      _showOpenFailed();
    }
  }

  void _showOpenFailed() => Get.snackbar('info'.tr, 'update.open_failed'.tr,
      snackPosition: SnackPosition.BOTTOM);

  String _releaseArch() {
    final abi = Abi.current().toString().toLowerCase();
    if (abi.contains('arm64')) {
      return Platform.isAndroid ? 'arm64-v8a' : 'arm64';
    }
    if (abi.contains('arm')) {
      return Platform.isAndroid ? 'armeabi-v7a' : 'armv7';
    }
    if (abi.contains('x64')) return 'x86_64';
    if (abi.contains('ia32')) return 'x86';
    return 'universal';
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
}
