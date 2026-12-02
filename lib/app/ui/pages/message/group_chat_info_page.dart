import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../constants/group_join_mode.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/chats.dart';
import '../../../models/group.dart';
import '../../../models/group_invite_request.dart';
import '../../../models/group_member.dart';
import '../../../services/client_config_store.dart';
import '../../../services/risk_actions.dart';
import '../../widgets/chat/chat_conversation_settings.dart';
import '../../widgets/dialog/app_dialog.dart';
import '../../widgets/icon/icon_font.dart';
import '../../widgets/profile/profile_section_widgets.dart';

/// 群聊详情与管理页
class GroupChatInfoPage extends StatefulWidget {
  const GroupChatInfoPage({super.key});

  @override
  State<GroupChatInfoPage> createState() => _GroupChatInfoPageState();
}

class _GroupChatInfoPageState extends State<GroupChatInfoPage> {
  late Chats _chat;
  bool _loading = true;
  List<GroupInviteRequest> _pendingRequests = [];

  ChatController get _controller => Get.find<ChatController>();
  String get _groupId => _chat.toId;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    _chat = args['chat'] as Chats;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    await _controller.group.fetchGroupInfo(_groupId);
    await _controller.group.getGroupMembers(_groupId, forceRefresh: true);
    if (_controller.group.hasAdminPermission(_groupId)) {
      await _loadPendingRequests();
    } else if (mounted) {
      setState(() => _pendingRequests = []);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadPendingRequests() async {
    final items = await _controller.group.fetchPendingInviteRequests(
      _groupId,
      forceRefresh: true,
    );
    if (mounted) setState(() => _pendingRequests = items);
  }

  Group? get _groupInfo => _controller.group.getGroupInfo(_groupId);

  String get _displayName => _groupInfo?.groupName ?? _chat.name;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary),
          onPressed: Get.back,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : RefreshIndicator(
              onRefresh: _loadData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  children: [
                    ProfileSectionWidgets.sectionGap(),
                    _buildMembersSection(),
                    if (_controller.group.hasAdminPermission(_groupId) &&
                        _pendingRequests.isNotEmpty) ...[
                      ProfileSectionWidgets.sectionGap(),
                      _buildPendingRequestsSection(),
                    ],
                    ProfileSectionWidgets.sectionGap(),
                    _buildGroupInfoSection(),
                    ProfileSectionWidgets.sectionGap(),
                    _buildSettingsSection(),
                    ProfileSectionWidgets.sectionGap(),
                    _buildActionsSection(),
                    const SizedBox(height: AppSizes.spacing24),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildMembersSection() {
    final members = _controller.group.getSortedMembers(_groupId);
    const previewCount = 15;
    final preview = members.take(previewCount).toList();

    return Container(
      color: AppColors.themed.cardSurface,
      padding: const EdgeInsets.all(AppSizes.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'group.members'.tr,
                style: TextStyle(
                  fontSize: AppSizes.font16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.themed.textPrimary,
                ),
              ),
              if (members.length > previewCount)
                TextButton(
                  onPressed: () => _showAllMembers(members),
                  child: Text('${'group.view_all'.tr} (${members.length})'),
                ),
            ],
          ),
          const SizedBox(height: AppSizes.spacing12),
          Wrap(
            spacing: AppSizes.spacing12,
            runSpacing: AppSizes.spacing12,
            children: [
              ...preview.map(_buildMemberTile),
              if (_controller.group.hasAdminPermission(_groupId))
                _buildAddMemberTile(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAddMemberTile() {
    return GestureDetector(
      onTap: () => Get.toNamed(
        '${Routes.HOME}${Routes.INVITE_GROUP_MEMBERS}',
        arguments: {'groupId': _groupId, 'groupName': _displayName},
      )?.then((_) => _loadData()),
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.themed.pageBackground,
                borderRadius: BorderRadius.circular(AppSizes.radius8),
                border: Border.all(color: AppColors.themed.divider),
              ),
              child: Icon(Icons.add, color: AppColors.themed.textSecondary),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _buildMemberTile(GroupMember member) {
    final avatar = AppConfig.getFullUrl(member.avatar);
    final isSelf = member.userId == _controller.userId.value;
    final roleLabel = member.isOwner
        ? 'group.owner'.tr
        : member.isAdmin
            ? 'group.admin'.tr
            : null;

    return GestureDetector(
      onTap: isSelf ? _editMyAlias : () => _showMemberActions(member),
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppSizes.radius12),
                  child: avatar.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: avatar,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _memberPlaceholder(),
                        )
                      : _memberPlaceholder(),
                ),
                if (member.isMuted)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        color: AppColors.error,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.volume_off,
                          size: 10, color: Colors.white),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              member.displayName,
              style: TextStyle(
                fontSize: 11,
                color: AppColors.themed.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            if (roleLabel != null)
              Text(
                roleLabel,
                style: const TextStyle(fontSize: 10, color: AppColors.primary),
              ),
          ],
        ),
      ),
    );
  }

  Widget _memberPlaceholder() {
    return Container(
      width: 48,
      height: 48,
      color: AppColors.themed.pageBackground,
      child: Icon(Iconfont.person, size: 22, color: AppColors.themed.textHint),
    );
  }

  Widget _buildGroupInfoSection() {
    final announcement = _groupInfo?.notification ?? '';
    final joinType = _groupInfo?.joinType ?? GroupJoinMode.approval;
    final canEdit = _controller.group.hasAdminPermission(_groupId);
    final me = _controller.group.getCurrentMember(_groupId);
    final myAlias = me?.displayName ?? '';

    final announcementPreview = announcement.isEmpty
        ? 'group.no_announcement'.tr
        : (announcement.length > 40
            ? '${announcement.substring(0, 40)}...'
            : announcement);

    return ProfileSectionWidgets.surfaceSection(
      children: [
        // 群头像修改入口（仅管理员）。此前 _pickGroupAvatar 实现完整却没有任何入口调用它。
        if (canEdit)
          ProfileSectionWidgets.infoTile(
            label: 'group.avatar'.tr,
            value: 'common.tap_to_edit'.tr,
            trailingIcon: Icons.chevron_right,
            onTap: _pickGroupAvatar,
          ),
        ProfileSectionWidgets.infoTile(
          label: 'group.name_label'.tr,
          value: _displayName,
          trailingIcon: canEdit ? Icons.chevron_right : null,
          onTap: canEdit ? _editGroupName : null,
        ),
        ProfileSectionWidgets.infoTile(
          label: 'group.announcement'.tr,
          value: announcementPreview,
          trailingIcon: Icons.chevron_right,
          onTap: _openAnnouncementPage,
        ),
        ProfileSectionWidgets.infoTile(
          label: 'group.my_alias'.tr,
          value: myAlias.isNotEmpty ? myAlias : 'common.not_set'.tr,
          trailingIcon: Icons.chevron_right,
          onTap: _editMyAlias,
        ),
        ProfileSectionWidgets.infoTile(
          label: 'group.join_mode'.tr,
          value: GroupJoinMode.label(joinType),
          trailingIcon: canEdit ? Icons.chevron_right : null,
          onTap: canEdit ? _showJoinModePicker : null,
          showDivider: false,
        ),
      ],
    );
  }

  void _openAnnouncementPage() {
    Get.toNamed(
      '${Routes.HOME}${Routes.GROUP_ANNOUNCEMENT}',
      arguments: {'groupId': _groupId},
    )?.then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _buildPendingRequestsSection() {
    return Container(
      color: AppColors.themed.cardSurface,
      padding: const EdgeInsets.all(AppSizes.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${'group.pending'.tr} (${_pendingRequests.length})',
            style: TextStyle(
              fontSize: AppSizes.font16,
              fontWeight: FontWeight.w600,
              color: AppColors.themed.textPrimary,
            ),
          ),
          const SizedBox(height: AppSizes.spacing12),
          ..._pendingRequests.map(_buildPendingRequestTile),
        ],
      ),
    );
  }

  Widget _buildPendingRequestTile(GroupInviteRequest request) {
    final avatar = AppConfig.getFullUrl(request.applyUserAvatar);
    final subtitle =
        request.message.isNotEmpty ? request.message : 'group.apply_join'.tr;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.spacing12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppSizes.radius8),
            child: avatar.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: avatar,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => _memberPlaceholder(),
                  )
                : SizedBox(
                    width: 44,
                    height: 44,
                    child: _memberPlaceholder(),
                  ),
          ),
          const SizedBox(width: AppSizes.spacing12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.applyUserName.isNotEmpty
                      ? request.applyUserName
                      : request.applyUserId,
                  style: const TextStyle(
                    fontSize: AppSizes.font15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: AppSizes.font12,
                    color: AppColors.themed.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _handleInviteDecision(request, false),
            child: Text('group.refuse'.tr,
                style: const TextStyle(color: AppColors.error)),
          ),
          TextButton(
            onPressed: () => _handleInviteDecision(request, true),
            child: Text('group.agree'.tr),
          ),
        ],
      ),
    );
  }

  Future<void> _handleInviteDecision(
    GroupInviteRequest request,
    bool accept,
  ) async {
    final ok = await _controller.group.approveInviteAsAdmin(
      requestId: request.requestId,
      groupId: _groupId,
      accept: accept,
    );
    if (!ok || !mounted) return;
    setState(() {
      _pendingRequests = _pendingRequests
          .where((e) => e.requestId != request.requestId)
          .toList();
    });
    await _controller.group.getGroupMembers(_groupId, forceRefresh: true);
    if (mounted) setState(() {});
  }

  Widget _buildSettingsSection() {
    final canManage = _controller.group.hasAdminPermission(_groupId);
    final muteAll = _groupInfo?.isAllMuted ?? false;
    final leading = <Widget>[
      if (canManage)
        ProfileSectionWidgets.switchTile(
          title: 'group.mute_all'.tr,
          value: muteAll,
          onChanged: (val) async {
            final ok = await _controller.group.setMuteAll(_groupId, val);
            if (ok && mounted) setState(() {});
          },
        ),
    ];

    return ChatConversationSettings(
      chat: _chat,
      leadingTiles: leading,
      clearConfirmMessage: 'chat_info.clear_group_confirm'.tr,
    );
  }

  Widget _buildActionsSection() {
    final isOwner = _controller.group.isOwner(_groupId);
    return ProfileSectionWidgets.surfaceSection(
      children: [
        // 举报入口：受服务端 report 开关 gate 显隐
        if (ClientConfigStore.getBool('im.risk.report.enabled', true))
          ProfileSectionWidgets.settingTile(
            title: 'risk.report_group'.tr,
            onTap: () => RiskActions.report(
              targetType: 'GROUP',
              targetId: _groupId,
            ),
          ),
        if (!isOwner)
          ProfileSectionWidgets.settingTile(
            title: 'group.quit'.tr,
            showArrow: false,
            textColor: AppColors.error,
            showDivider: false,
            onTap: _handleQuitGroup,
          ),
        if (isOwner)
          ProfileSectionWidgets.settingTile(
            title: 'group.dismiss'.tr,
            showArrow: false,
            textColor: AppColors.error,
            showDivider: false,
            onTap: _handleDismissGroup,
          ),
      ],
    );
  }

  Future<void> _editGroupName() async {
    final name = await AppDialog.input(
      title: 'group.edit_name'.tr,
      hintText: 'group.input_name_hint'.tr,
      initialValue: _displayName,
    );

    if (name == null || name.isEmpty || name == _displayName) return;
    final ok = await _controller.group.updateGroupName(_groupId, name);
    if (ok && mounted) setState(() {});
  }

  Future<void> _pickGroupAvatar() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (image == null) return;

    final ok =
        await _controller.group.updateGroupAvatar(_groupId, File(image.path));
    if (ok && mounted) setState(() {});
  }

  void _showJoinModePicker() {
    final current = _groupInfo?.joinType ?? GroupJoinMode.approval;
    Get.bottomSheet(
      Container(
        decoration: BoxDecoration(
          color: AppColors.themed.cardSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'group.select_join_mode'.tr,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              ...[
                GroupJoinMode.free,
                GroupJoinMode.approval,
                GroupJoinMode.forbidden,
              ].map((mode) {
                final selected = current == mode;
                return ListTile(
                  title: Text(GroupJoinMode.label(mode)),
                  trailing: selected
                      ? const Icon(Icons.check, color: AppColors.primary)
                      : null,
                  onTap: () async {
                    Get.back();
                    if (mode == current) return;
                    final ok =
                        await _controller.group.setJoinMode(_groupId, mode);
                    if (ok && mounted) setState(() {});
                  },
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editMyAlias() async {
    final me = _controller.group.getCurrentMember(_groupId);
    final alias = await AppDialog.input(
      title: 'group.my_alias'.tr,
      hintText: 'group.alias_hint'.tr,
      initialValue: me?.groupNickname ?? '',
      // 群昵称允许清空（清空即恢复显示原名）
      allowEmpty: true,
    );

    if (alias == null) return;

    final ok = await _controller.group.updateMyGroupNickname(_groupId, alias);
    if (!mounted || !ok) return;

    // 等对话框关闭后再刷新，避免与 Overlay 卸载帧冲突
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void _showAllMembers(List<GroupMember> members) {
    Get.bottomSheet(
      Container(
        constraints: BoxConstraints(maxHeight: Get.height * 0.7),
        decoration: BoxDecoration(
          color: AppColors.themed.cardSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'group.all_members'.tr,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            Expanded(
              child: ListView.separated(
                itemCount: members.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 72),
                itemBuilder: (_, index) {
                  final member = members[index];
                  final isSelf = member.userId == _controller.userId.value;
                  final memberAvatar = AppConfig.getFullUrl(member.avatar);
                  return ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(AppSizes.radius8),
                      child: memberAvatar.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: memberAvatar,
                              width: 40,
                              height: 40,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: _memberPlaceholder()),
                            )
                          : SizedBox(
                              width: 40,
                              height: 40,
                              child: _memberPlaceholder()),
                    ),
                    title: Text(member.displayName),
                    subtitle: member.isOwner
                        ? Text('group.owner'.tr)
                        : member.isAdmin
                            ? Text('group.admin'.tr)
                            : null,
                    trailing: member.isMuted
                        ? Icon(Icons.volume_off,
                            size: 18, color: AppColors.themed.textHint)
                        : null,
                    onTap: isSelf
                        ? _editMyAlias
                        : () {
                            Get.back();
                            _showMemberActions(member);
                          },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      isScrollControlled: true,
    );
  }

  void _showMemberActions(GroupMember member) {
    if (member.userId == _controller.userId.value) return;

    final group = _controller.group;
    final isOwner = group.isOwner(_groupId);
    final hasAdmin = group.hasAdminPermission(_groupId);
    final targetIsOwner = member.isOwner;
    final targetIsAdmin = member.isAdmin;

    if (!hasAdmin) return;
    if (!isOwner && (targetIsOwner || targetIsAdmin)) return;

    final actions = <Widget>[];

    if (isOwner) {
      actions.add(ListTile(
        leading: const Icon(Icons.admin_panel_settings_outlined),
        title: Text(
            member.isAdmin ? 'group.unset_admin'.tr : 'group.set_admin'.tr),
        onTap: () async {
          Get.back();
          await group.setAdmin(
            _groupId,
            member.userId,
            asAdmin: !member.isAdmin,
          );
          if (mounted) setState(() {});
        },
      ));
      actions.add(ListTile(
        leading: const Icon(Icons.swap_horiz),
        title: Text('group.transfer_owner'.tr),
        onTap: () async {
          Get.back();
          final confirm = await _confirm(
              'group.transfer_confirm'.trArgs([member.displayName]),
              title: 'group.transfer_owner'.tr,
              danger: true);
          if (!confirm) return;
          await group.transferOwner(_groupId, member.userId);
          if (mounted) setState(() {});
        },
      ));
    }

    actions.add(ListTile(
      leading: Icon(member.isMuted ? Icons.volume_up : Icons.volume_off),
      title: Text(member.isMuted ? 'group.unmute'.tr : 'group.mute'.tr),
      onTap: () async {
        Get.back();
        await group.muteMember(_groupId, member.userId, !member.isMuted);
        if (mounted) setState(() {});
      },
    ));

    if (!targetIsOwner) {
      actions.add(ListTile(
        leading:
            const Icon(Icons.person_remove_outlined, color: AppColors.error),
        title: Text('group.kick'.tr,
            style: const TextStyle(color: AppColors.error)),
        onTap: () async {
          Get.back();
          final confirm = await _confirm(
              'group.kick_confirm'.trArgs([member.displayName]),
              title: 'group.kick'.tr,
              danger: true);
          if (!confirm) return;
          await group.kickMember(_groupId, member.userId);
          if (mounted) setState(() {});
        },
      ));
    }

    Get.bottomSheet(
      Container(
        decoration: BoxDecoration(
          color: AppColors.themed.cardSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  member.displayName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ...actions,
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  /// 全局统一走 [AppDialog]（见 widgets/dialog/app_dialog.dart），不要再用原生 AlertDialog。
  /// [danger] 为真时确认按钮为红色（退群/解散/踢人这类不可逆操作）。
  Future<bool> _confirm(String message, {String? title, bool danger = false}) {
    final fn = danger ? AppDialog.danger : AppDialog.confirm;
    return fn(
      title: title ?? 'info'.tr,
      content: message,
      confirmText: danger ? 'confirm'.tr : null,
    );
  }

  Future<void> _handleQuitGroup() async {
    final confirm = await _confirm('group.quit_confirm'.tr,
        title: 'group.quit'.tr, danger: true);
    if (!confirm) return;

    final ok = await _controller.group.quitGroup(_groupId);
    if (!ok) return;

    await _controller.removeChat(_chat);
    Get.back();
    Get.back();
    Get.snackbar('info'.tr, 'group.quit_success'.tr);
  }

  Future<void> _handleDismissGroup() async {
    final confirm = await _confirm('group.dismiss_confirm'.tr,
        title: 'group.dismiss'.tr, danger: true);
    if (!confirm) return;

    final ok = await _controller.group.dismissGroup(_groupId);
    if (!ok) return;

    await _controller.removeChat(_chat);
    Get.back();
    Get.back();
    Get.snackbar('info'.tr, 'group.dismiss_success'.tr);
  }
}
