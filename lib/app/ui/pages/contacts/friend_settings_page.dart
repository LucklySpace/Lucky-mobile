import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/contact_controller.dart';
import '../../../models/friend.dart';
import '../../../services/client_config_store.dart';
import '../../../services/risk_actions.dart';
import '../../widgets/dialog/app_dialog.dart';
import '../../widgets/profile/profile_section_widgets.dart';

/// 好友设置页（由好友资料页右上角「···」进入）。
///
/// **只做后端真正支持的能力**：编辑备注（updateFriendRemark）、加入黑名单（blockFriend /
/// unblockFriend，基于 im_friend_blacklist 表）、删除联系人（deleteFriendById）。
/// 微信那套「设置权限 / 推荐给朋友 / 星标朋友 / 投诉」后端无对应接口，摆上去只能是假按钮，故不做。
class FriendSettingsPage extends StatefulWidget {
  const FriendSettingsPage({super.key});

  @override
  State<FriendSettingsPage> createState() => _FriendSettingsPageState();
}

class _FriendSettingsPageState extends State<FriendSettingsPage> {
  ContactController get _contact => Get.find<ContactController>();

  Friend? _friend;
  late final String _friendId;
  late final String _userId;

  /// 是否已拉黑。进页面查一次黑名单确定开关初值。
  bool _blocked = false;
  bool _blocking = false;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    _friend = args['friend'] as Friend?;
    _friendId = (args['friendId'] ?? _friend?.friendId ?? '').toString();
    _userId = (args['userId'] ?? '').toString();
    if (_friendId.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Get.back());
      return;
    }
    // 入口在资料页 AppBar，拿不到已加载的 friend，这里按 id 自取一次以显示当前备注
    if (_friend == null) _loadFriend();
    _loadBlockState();
  }

  Future<void> _loadFriend() async {
    try {
      final friend = await _contact.getFriend(_userId, _friendId);
      if (mounted) setState(() => _friend = friend);
    } catch (e) {
      // 取不到只影响备注回显，不阻断页面（删除仍可用）
      debugPrint('加载好友信息失败: $e');
    }
  }

  Future<void> _loadBlockState() async {
    final blacklist = await _contact.fetchBlacklist();
    if (!mounted) return;
    setState(() => _blocked = blacklist.any((f) => f.friendId == _friendId));
  }

  String get _remark => _friend?.remark ?? '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('friend.settings_title'.tr),
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: Get.back,
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            ProfileSectionWidgets.sectionGap(),
            ProfileSectionWidgets.surfaceSection(
              children: [
                ProfileSectionWidgets.infoTile(
                  label: 'friend.edit_remark'.tr,
                  value: _remark.isNotEmpty ? _remark : 'friend.not_set'.tr,
                  trailingIcon: Icons.chevron_right,
                  onTap: _editRemark,
                ),
              ],
            ),
            ProfileSectionWidgets.sectionGap(),
            ProfileSectionWidgets.surfaceSection(
              children: [
                ProfileSectionWidgets.switchTile(
                  title: 'friend.block'.tr,
                  value: _blocked,
                  onChanged: _toggleBlock,
                ),
              ],
            ),
            // 拉黑后对方从通讯录消失，本页也就进不来了 → 必须告诉用户去哪解除
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSizes.spacing20, AppSizes.spacing8, AppSizes.spacing20, 0),
              child: Text(
                'friend.block_hint'.tr,
                style: TextStyle(
                  fontSize: AppSizes.font12,
                  color: AppColors.themed.textHint,
                  height: 1.4,
                ),
              ),
            ),
            // 举报入口：受服务端 report 开关 gate 显隐
            if (ClientConfigStore.getBool('im.risk.report.enabled', true)) ...[
              ProfileSectionWidgets.sectionGap(),
              ProfileSectionWidgets.surfaceSection(
                children: [
                  ProfileSectionWidgets.settingTile(
                    title: 'risk.report_user'.tr,
                    showDivider: false,
                    onTap: () => RiskActions.report(
                      targetType: 'USER',
                      targetId: _friendId,
                    ),
                  ),
                ],
              ),
            ],
            ProfileSectionWidgets.sectionGap(),
            ProfileSectionWidgets.surfaceSection(
              children: [
                ProfileSectionWidgets.settingTile(
                  title: 'friend.delete_contact'.tr,
                  textColor: AppColors.error,
                  showArrow: false,
                  showDivider: false,
                  onTap: _deleteFriend,
                ),
              ],
            ),
            const SizedBox(height: AppSizes.spacing32),
          ],
        ),
      ),
    );
  }

  Future<void> _editRemark() async {
    final remark = await AppDialog.input(
      title: 'friend.set_remark'.tr,
      hintText: 'friend.input_remark'.tr,
      initialValue: _remark,
      // 备注允许清空（清空即恢复显示原昵称）
      allowEmpty: true,
    );
    if (remark == null) return;

    final ok = await _contact.updateFriendRemark(_friendId, remark);
    if (!ok || !mounted) return;
    setState(() => _friend?.remark = remark);
  }

  /// 拉黑前二次确认（会影响收消息）；解除拉黑无破坏性，直接执行。
  Future<void> _toggleBlock(bool next) async {
    if (_blocking) return; // 请求在途，忽略重复点击
    if (next) {
      final confirm = await AppDialog.confirm(
        title: 'friend.block'.tr,
        content: 'friend.block_confirm'.tr,
      );
      if (!confirm) return;
    }

    setState(() => _blocking = true);
    final ok = next
        ? await _contact.blockFriend(_friendId)
        : await _contact.unblockFriend(_friendId);
    if (!mounted) return;
    setState(() {
      _blocking = false;
      // 失败时不翻转开关，避免 UI 与服务端不一致
      if (ok) _blocked = next;
    });
  }

  Future<void> _deleteFriend() async {
    final confirm = await AppDialog.danger(
      title: 'friend.delete'.tr,
      content: 'friend.delete_confirm'.tr,
      confirmText: 'delete'.tr,
    );
    if (!confirm) return;

    try {
      await _contact.deleteFriend(_friendId);
      if (!mounted) return;
      // 好友已删除：设置页和资料页都失去意义，一起退回列表
      Get.back();
      Get.back();
    } catch (e) {
      Get.snackbar('error'.tr, 'friend.delete_failed'.trParams({'error': '$e'}),
          snackPosition: SnackPosition.BOTTOM);
    }
  }
}
