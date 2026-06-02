import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/contact_controller.dart';
import '../../../models/friend.dart';
import '../../widgets/contacts/friend_picker_list.dart';
import '../../widgets/profile/profile_section_widgets.dart';

/// 邀请好友加入已有群聊
class InviteGroupMembersPage extends StatefulWidget {
  const InviteGroupMembersPage({super.key});

  @override
  State<InviteGroupMembersPage> createState() => _InviteGroupMembersPageState();
}

class _InviteGroupMembersPageState extends State<InviteGroupMembersPage> {
  final ContactController _contactController = Get.find<ContactController>();
  final ChatController _chatController = Get.find<ChatController>();
  final Set<String> _selectedIds = {};
  bool _submitting = false;

  late final String _groupId;
  late final String _groupName;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    _groupId = args['groupId']?.toString() ?? '';
    _groupName = args['groupName']?.toString() ?? '群聊';
    if (_contactController.contactsList.isEmpty) {
      _contactController.fetchContacts();
    }
    if (_groupId.isNotEmpty) {
      _chatController.group.getGroupMembers(_groupId);
    }
  }

  void _toggleFriend(Friend friend) {
    setState(() {
      if (_selectedIds.contains(friend.friendId)) {
        _selectedIds.remove(friend.friendId);
      } else {
        _selectedIds.add(friend.friendId);
      }
    });
  }

  Future<void> _submit() async {
    if (_submitting || _groupId.isEmpty) return;
    setState(() => _submitting = true);

    final ok = await _chatController.group.inviteMembers(
      _groupId,
      _selectedIds.toList(),
    );

    if (ok && mounted) Get.back(result: true);
    if (mounted) setState(() => _submitting = false);
  }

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
          onPressed: () => Get.back(),
        ),
        title: Text(
          'group.invite_title'.tr,
          style: TextStyle(fontSize: AppSizes.font18),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: _submitting || _selectedIds.isEmpty ? null : _submit,
            child: _submitting
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text('${'group.invite'.tr} (${_selectedIds.length})'),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileSectionWidgets.sectionGap(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing20),
            child: Text(
              'group.invite_select'.tr,
              style: TextStyle(
                color: AppColors.themed.textSecondary,
                fontSize: AppSizes.font13,
              ),
            ),
          ),
          SizedBox(height: AppSizes.spacing8),
          Expanded(
            child: Obx(
              () {
                final friends =
                    List<Friend>.from(_contactController.contactsList);
                final existingIds = _chatController.group
                        .groupMembers[_groupId]
                        ?.keys
                        .toSet() ??
                    {};
                final candidates = friends
                    .where((f) => !existingIds.contains(f.friendId))
                    .toList();

                return FriendPickerList(
                  friends: candidates,
                  selectedIds: _selectedIds,
                  onToggle: _toggleFriend,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
