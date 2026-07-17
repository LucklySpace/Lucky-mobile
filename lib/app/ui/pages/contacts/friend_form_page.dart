import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/contact_controller.dart';
import '../../widgets/icon/icon_font.dart';

/// 好友相关表单模式
enum FriendFormMode {
  /// 发送好友请求（验证信息）
  sendRequest,

  /// 通过好友验证（可选备注）
  approveRequest,

  /// 编辑好友备注
  editRemark,
}

/// 好友表单页参数
class FriendFormArgs {
  final FriendFormMode mode;
  final String targetUserId;
  final String targetName;
  final String? targetAvatar;
  final String? requestId;
  final String? initialText;

  const FriendFormArgs({
    required this.mode,
    required this.targetUserId,
    required this.targetName,
    this.targetAvatar,
    this.requestId,
    this.initialText,
  });

  Map<String, dynamic> toMap() => {
        'mode': mode.name,
        'targetUserId': targetUserId,
        'targetName': targetName,
        'targetAvatar': targetAvatar,
        'requestId': requestId,
        'initialText': initialText,
      };

  factory FriendFormArgs.fromArguments(dynamic raw) {
    if (raw is! Map) {
      throw ArgumentError('FriendFormArgs requires a Map argument');
    }
    final map = Map<String, dynamic>.from(raw);
    return FriendFormArgs(
      mode: FriendFormMode.values.byName(map['mode'] as String? ?? 'sendRequest'),
      targetUserId: map['targetUserId']?.toString() ?? '',
      targetName: map['targetName']?.toString() ?? '',
      targetAvatar: map['targetAvatar']?.toString(),
      requestId: map['requestId']?.toString(),
      initialText: map['initialText']?.toString(),
    );
  }
}

/// 好友请求 / 审批 / 备注 统一表单页
class FriendFormPage extends StatefulWidget {
  const FriendFormPage({super.key});

  @override
  State<FriendFormPage> createState() => _FriendFormPageState();
}

class _FriendFormPageState extends State<FriendFormPage> {
  late final FriendFormArgs _args;
  late final TextEditingController _textController;
  final ContactController _controller = Get.find<ContactController>();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _args = FriendFormArgs.fromArguments(Get.arguments);
    _textController = TextEditingController(text: _args.initialText ?? '');
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  String get _title {
    switch (_args.mode) {
      case FriendFormMode.sendRequest:
        return 'friend.send_request'.tr;
      case FriendFormMode.approveRequest:
        return 'friend.approve_request'.tr;
      case FriendFormMode.editRemark:
        return 'friend.set_remark'.tr;
    }
  }

  String get _fieldLabel {
    switch (_args.mode) {
      case FriendFormMode.sendRequest:
        return 'friend.verify_message'.tr;
      case FriendFormMode.approveRequest:
        return 'friend.remark_optional'.tr;
      case FriendFormMode.editRemark:
        return 'friend.remark_name'.tr;
    }
  }

  String get _hintText {
    switch (_args.mode) {
      case FriendFormMode.sendRequest:
        return 'friend.verify_hint'.tr;
      case FriendFormMode.approveRequest:
        return 'friend.remark_hint'.tr;
      case FriendFormMode.editRemark:
        return 'friend.input_remark'.tr;
    }
  }

  String get _submitText {
    switch (_args.mode) {
      case FriendFormMode.sendRequest:
        return 'send'.tr;
      case FriendFormMode.approveRequest:
        return 'common.complete'.tr;
      case FriendFormMode.editRemark:
        return 'save'.tr;
    }
  }

  int get _maxLength {
    switch (_args.mode) {
      case FriendFormMode.sendRequest:
        return 50;
      case FriendFormMode.approveRequest:
      case FriendFormMode.editRemark:
        return 20;
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);

    try {
      final text = _textController.text.trim();
      var success = false;

      switch (_args.mode) {
        case FriendFormMode.sendRequest:
          success = await _controller.sendFriendRequest(
            _args.targetUserId,
            text.isEmpty ? 'friend.request_add'.tr : text,
          );
          break;
        case FriendFormMode.approveRequest:
          final requestId = _args.requestId;
          if (requestId == null || requestId.isEmpty) {
            _controller.showError('friend.request_id_invalid'.tr);
            return;
          }
          success = await _controller.handleFriendApprove(
            requestId,
            true,
            remark: text.isEmpty ? null : text,
          );
          break;
        case FriendFormMode.editRemark:
          success = await _controller.updateFriendRemark(
            _args.targetUserId,
            text,
          );
          break;
      }

      if (success && mounted) {
        Get.back(result: true);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text(_title),
        centerTitle: true,
        elevation: 0,
        backgroundColor: AppColors.themed.cardSurface,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary, size: 20),
          onPressed: _submitting ? null : Get.back,
        ),
      ),
      body: Column(
        children: [
          _buildHeader(),
          const SizedBox(height: AppSizes.spacing12),
          _buildForm(),
          const Spacer(),
          _buildSubmitButton(),
          const SizedBox(height: AppSizes.spacing32),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      color: AppColors.themed.cardSurface,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing20,
        vertical: AppSizes.spacing24,
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppSizes.radius8),
            child: Container(
              width: 56,
              height: 56,
              color: AppColors.themed.pageBackground,
              child: _args.targetAvatar != null && _args.targetAvatar!.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: _args.targetAvatar!,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Icon(
                        Iconfont.person,
                        color: AppColors.themed.textHint,
                        size: 32,
                      ),
                    )
                  : Icon(Iconfont.person, color: AppColors.themed.textHint, size: 32),
            ),
          ),
          const SizedBox(width: AppSizes.spacing16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _args.targetName,
                  style: TextStyle(
                    fontSize: AppSizes.font18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.themed.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSizes.spacing4),
                Text(
                  'ID: ${_args.targetUserId}',
                  style: TextStyle(
                    fontSize: AppSizes.font13,
                    color: AppColors.themed.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm() {
    return Container(
      color: AppColors.themed.cardSurface,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing20,
        vertical: AppSizes.spacing16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _fieldLabel,
            style: TextStyle(
              fontSize: AppSizes.font14,
              color: AppColors.themed.textSecondary,
            ),
          ),
          const SizedBox(height: AppSizes.spacing8),
          TextField(
            controller: _textController,
            maxLength: _maxLength,
            maxLines: _args.mode == FriendFormMode.sendRequest ? 3 : 1,
            autofocus: true,
            decoration: InputDecoration(
              hintText: _hintText,
              filled: true,
              fillColor: AppColors.themed.pageBackground,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSizes.radius8),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.all(AppSizes.spacing12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing20),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: ElevatedButton(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius8),
            ),
            elevation: 0,
          ),
          child: _submitting
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  _submitText,
                  style: const TextStyle(
                    fontSize: AppSizes.font16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}
