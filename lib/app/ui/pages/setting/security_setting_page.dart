import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/contact_controller.dart';
import '../../../controller/user_controller.dart';
import '../../../api/api_service.dart';
import '../../../../utils/rsa.dart';
import '../../../models/friend.dart';
import '../../widgets/dialog/app_dialog.dart';
import '../../widgets/icon/icon_font.dart';

/// 账号与安全页面
class SecuritySettingPage extends StatelessWidget {
  const SecuritySettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(),
      body: ListView(
        children: [
          const SizedBox(height: AppSizes.spacing12),

          // 账号安全
          _buildSection('security.account_section'.tr, [
            _buildSettingTile(
              'security.change_password'.tr,
              onTap: _changePassword,
            ),
            _buildSettingTile(
              'security.delete_account'.tr,
              onTap: _deleteAccount,
              danger: true,
            ),
          ]),

          // 黑名单管理
          _buildSection('security.blacklist'.tr, [
            _buildBlackListTile(),
          ]),

          const SizedBox(height: AppSizes.spacing32),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text('security.title'.tr),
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
          margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
          decoration: BoxDecoration(
            color: AppColors.themed.cardSurface,
            borderRadius: BorderRadius.circular(AppSizes.radius12),
          ),
          child: Column(
            children: children.asMap().entries.map((entry) {
              return Column(
                children: [
                  entry.value,
                  if (entry.key < children.length - 1)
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

  /// 构建普通设置项
  Widget _buildSettingTile(
    String title, {
    required VoidCallback onTap,
    bool danger = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSizes.radius12),
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.spacing16, vertical: AppSizes.spacing16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                    fontSize: AppSizes.font16,
                    color: danger
                        ? AppColors.error
                        : AppColors.themed.textPrimary),
              ),
            ),
            Icon(Iconfont.fromName('right'),
                size: 14, color: AppColors.themed.textHint),
          ],
        ),
      ),
    );
  }

  Future<void> _changePassword() async {
    final oldPassword = await AppDialog.input(
      title: 'security.old_password'.tr,
      hintText: 'security.password_hint'.tr,
      obscureText: true,
      maxLength: 64,
    );
    if (oldPassword == null) return;
    final newPassword = await AppDialog.input(
      title: 'security.new_password'.tr,
      hintText: 'security.password_hint'.tr,
      obscureText: true,
      maxLength: 64,
    );
    if (newPassword == null) return;
    final confirmation = await AppDialog.input(
      title: 'security.confirm_password'.tr,
      obscureText: true,
      maxLength: 64,
    );
    if (confirmation == null) return;
    if (newPassword.length < 8) {
      Get.snackbar('info'.tr, 'security.password_too_short'.tr);
      return;
    }
    if (newPassword != confirmation) {
      Get.snackbar('info'.tr, 'security.password_mismatch'.tr);
      return;
    }
    if (newPassword == oldPassword) {
      Get.snackbar('info'.tr, 'security.password_unchanged'.tr);
      return;
    }

    final user = UserController.to;
    if (user.publicKey.isEmpty) await user.getPublicKey();
    if (user.publicKey.isEmpty) {
      Get.snackbar('info'.tr, 'security.public_key_failed'.tr);
      return;
    }
    final response = await ApiService.to.changePassword({
      'userId': int.tryParse(user.userId.value) ?? user.userId.value,
      'oldPassword': await RSAService.encrypt(oldPassword, user.publicKey),
      'newPassword': await RSAService.encrypt(newPassword, user.publicKey),
    });
    if (!response.isSuccess || response.data != true) {
      Get.snackbar('info'.tr, response.message);
      return;
    }
    Get.snackbar('info'.tr, 'security.password_changed'.tr);
    await user.logout();
  }

  Future<void> _deleteAccount() async {
    final confirmed = await AppDialog.danger(
      title: 'security.delete_account'.tr,
      content: 'security.delete_account_confirm'.tr,
    );
    if (!confirmed) return;
    final response = await ApiService.to.deleteCurrentUser();
    if (!response.isSuccess || response.data != true) {
      Get.snackbar('info'.tr, response.message);
      return;
    }
    await UserController.to.logout();
  }

  /// 构建黑名单项
  Widget _buildBlackListTile() {
    return InkWell(
      onTap: () =>
          Get.to(() => const BlacklistPage(), transition: Transition.cupertino),
      borderRadius: BorderRadius.circular(AppSizes.radius12),
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.spacing16, vertical: AppSizes.spacing16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'security.blacklist'.tr,
                style: TextStyle(
                    fontSize: AppSizes.font16,
                    color: AppColors.themed.textPrimary),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.themed.divider,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '3',
                style: TextStyle(
                    color: AppColors.themed.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
            Icon(Iconfont.fromName('right'),
                size: 14, color: AppColors.themed.textHint),
          ],
        ),
      ),
    );
  }
}

/// 黑名单管理页面。
///
/// **这是解除拉黑的唯一入口**：拉黑后对方会从联系人列表消失，好友资料页也就进不去了，
/// 设置页里的那个开关够不着——所以解除必须在这里做，否则拉黑就是个单向死胡同。
class BlacklistPage extends StatefulWidget {
  const BlacklistPage({super.key});

  @override
  State<BlacklistPage> createState() => _BlacklistPageState();
}

class _BlacklistPageState extends State<BlacklistPage> {
  ContactController get _contact => Get.find<ContactController>();

  List<Friend> _blacklist = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await _contact.fetchBlacklist();
    if (!mounted) return;
    setState(() {
      _blacklist = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('security.blacklist'.tr),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: Get.back,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _blacklist.isEmpty
              ? _buildEmptyState()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        vertical: AppSizes.spacing12),
                    itemCount: _blacklist.length,
                    itemBuilder: (context, index) {
                      final friend = _blacklist[index];
                      return Column(
                        children: [
                          _buildBlacklistItem(friend),
                          if (index < _blacklist.length - 1)
                            Divider(
                                height: 1,
                                indent: 76,
                                color: AppColors.themed.divider),
                        ],
                      );
                    },
                  ),
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Iconfont.fromName('71shibai'),
              size: 80,
              color: AppColors.themed.textHint.withValues(alpha: 0.3)),
          const SizedBox(height: AppSizes.spacing16),
          Text('security.blacklist_empty'.tr,
              style: TextStyle(
                  fontSize: AppSizes.font15, color: AppColors.themed.textHint)),
        ],
      ),
    );
  }

  Widget _buildBlacklistItem(Friend friend) {
    final name = friend.displayName;
    final avatar = friend.fullAvatar;
    return Container(
      color: AppColors.themed.cardSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.spacing20, vertical: AppSizes.spacing12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSizes.radius8),
              child: avatar.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: avatar,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _avatarFallback(name),
                    )
                  : _avatarFallback(name),
            ),
            const SizedBox(width: AppSizes.spacing16),
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: AppColors.themed.textPrimary)),
            ),
            TextButton(
              onPressed: () => _unblock(friend),
              style: TextButton.styleFrom(
                backgroundColor: AppColors.themed.pageBackground,
                foregroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 32),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSizes.radius16)),
              ),
              child: Text('security.unblock'.tr,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w500)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatarFallback(String name) {
    return Container(
      width: 48,
      height: 48,
      color: AppColors.primary.withValues(alpha: 0.1),
      alignment: Alignment.center,
      child: Text(
        name.isNotEmpty ? name.characters.first : '?',
        style: const TextStyle(
            color: AppColors.primary,
            fontWeight: FontWeight.bold,
            fontSize: 20),
      ),
    );
  }

  Future<void> _unblock(Friend friend) async {
    final name = friend.displayName;
    final confirm = await AppDialog.confirm(
      title: 'security.unblock_title'.tr,
      content: 'security.unblock_confirm'.trParams({'name': name}),
    );
    if (!confirm) return;

    final ok = await _contact.unblockFriend(friend.friendId);
    if (ok && mounted) {
      // 就地移除，避免再拉一次接口
      setState(
          () => _blacklist.removeWhere((f) => f.friendId == friend.friendId));
    }
  }
}
