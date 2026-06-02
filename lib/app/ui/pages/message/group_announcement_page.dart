import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../../../models/group.dart';

/// 群公告展示页（参考微信：全员可查看，群主/管理员可编辑）
class GroupAnnouncementPage extends StatefulWidget {
  const GroupAnnouncementPage({super.key});

  @override
  State<GroupAnnouncementPage> createState() => _GroupAnnouncementPageState();
}

class _GroupAnnouncementPageState extends State<GroupAnnouncementPage> {
  late final String _groupId;
  bool _editing = false;
  late final TextEditingController _editor;

  ChatController get _controller => Get.find<ChatController>();

  bool get _canEdit => _controller.group.hasAdminPermission(_groupId);

  Group? get _groupInfo => _controller.group.getGroupInfo(_groupId);

  String get _announcement => _groupInfo?.announcement ?? '';

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    _groupId = args['groupId']?.toString() ?? '';
    _editor = TextEditingController();
    if (_groupId.isNotEmpty) {
      _controller.group.fetchGroupInfo(_groupId).then((_) {
        if (mounted) {
          _editor.text = _announcement;
          setState(() {});
        }
      });
    }
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final content = _editor.text.trim();
    final ok = await _controller.group.setAnnouncement(_groupId, content);
    if (!ok || !mounted) return;
    setState(() => _editing = false);
  }

  void _startEdit() {
    _editor.text = _announcement;
    setState(() => _editing = true);
  }

  void _cancelEdit() {
    _editor.text = _announcement;
    setState(() => _editing = false);
  }

  Widget _buildBody() {
    if (_editing) {
      return Padding(
        padding: const EdgeInsets.all(AppSizes.spacing16),
        child: TextField(
          controller: _editor,
          autofocus: true,
          maxLines: null,
          minLines: 12,
          maxLength: 500,
          decoration: InputDecoration(
            hintText: 'group.input_announcement'.tr,
            border: InputBorder.none,
            counterStyle: TextStyle(color: AppColors.themed.textHint),
          ),
          style: TextStyle(
            fontSize: AppSizes.font16,
            height: 1.6,
            color: AppColors.themed.textPrimary,
          ),
        ),
      );
    }

    if (_announcement.isEmpty) {
      return Center(
        child: Text(
          'group.no_announcement'.tr,
          style: TextStyle(
            fontSize: AppSizes.font15,
            color: AppColors.themed.textHint,
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSizes.spacing16),
      child: Text(
        _announcement,
        style: TextStyle(
          fontSize: AppSizes.font16,
          height: 1.6,
          color: AppColors.themed.textPrimary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.cardSurface,
      appBar: AppBar(
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary),
          onPressed: () => Get.back(),
        ),
        title: Text(
          'group.announcement'.tr,
          style: TextStyle(
            fontSize: AppSizes.font16,
            fontWeight: FontWeight.w600,
            color: AppColors.themed.textPrimary,
          ),
        ),
        actions: [
          if (_canEdit && !_editing)
            TextButton(
              onPressed: _startEdit,
              child: Text('edit'.tr),
            ),
          if (_editing) ...[
            TextButton(
              onPressed: _cancelEdit,
              child: Text('cancel'.tr),
            ),
            TextButton(
              onPressed: _save,
              child: Text('confirm'.tr),
            ),
          ],
        ],
      ),
      body: _buildBody(),
    );
  }
}
