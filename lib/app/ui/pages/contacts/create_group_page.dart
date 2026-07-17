import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/contact_controller.dart';
import '../../../models/friend.dart';
import '../../widgets/contacts/friend_picker_list.dart';
import '../../widgets/profile/profile_section_widgets.dart';

/// 创建群聊：选择好友并填写群名称
class CreateGroupPage extends StatefulWidget {
  const CreateGroupPage({super.key});

  @override
  State<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends State<CreateGroupPage> {
  final ContactController _contactController = Get.find<ContactController>();
  final ChatController _chatController = Get.find<ChatController>();
  final TextEditingController _nameController = TextEditingController();
  final Set<String> _selectedIds = {};
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (_contactController.contactsList.isEmpty) {
      _contactController.fetchContacts();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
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
    if (_submitting) return;
    setState(() => _submitting = true);

    final ok = await _chatController.createGroup(
      _nameController.text,
      _selectedIds.toList(),
    );

    if (ok) {
      await _contactController.fetchGroups();
      await _chatController.fetchMessages();
      // if (mounted) Get.back();
      Get.toNamed('${Routes.HOME}${Routes.MESSAGE}');
    }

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
          onPressed: Get.back,
        ),
        title: Text('group.create'.tr, style: const TextStyle(fontSize: AppSizes.font18)),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: _submitting || _selectedIds.isEmpty ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text('common.complete'.tr),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileSectionWidgets.surfaceSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSizes.spacing20,
                  vertical: AppSizes.spacing12,
                ),
                child: TextField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    hintText: 'group.input_name'.tr,
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  style: const TextStyle(fontSize: AppSizes.font16),
                ),
              ),
            ],
          ),
          ProfileSectionWidgets.sectionGap(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing20),
            child: Text(
              '${'group.select_friends'.tr}（${_selectedIds.length}）',
              style: TextStyle(
                color: AppColors.themed.textSecondary,
                fontSize: AppSizes.font13,
              ),
            ),
          ),
          const SizedBox(height: AppSizes.spacing8),
          Expanded(
            child: Obx(
              () => FriendPickerList(
                friends: List<Friend>.from(_contactController.contactsList),
                selectedIds: _selectedIds,
                onToggle: _toggleFriend,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
