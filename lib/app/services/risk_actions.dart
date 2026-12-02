import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../api/api_service.dart';
import '../ui/widgets/dialog/app_dialog.dart';

/// 举报动作的可复用入口——用户/消息/群三处举报都收口到这里，避免各入口各写一套弹窗。
///
/// 流程：先选原因（底部菜单，6 项），再填可选说明（多行输入，允许空），提交后气泡提示成败。
/// reporter 身份由网关从 token 注入，body 不传；requestId 每次新生成用于服务端幂等去重。
class RiskActions {
  RiskActions._();

  /// 举报原因枚举（与后端 reason ∈ SPAM|FRAUD|HARASSMENT|ILLEGAL_CONTENT|IMPERSONATION|OTHER 对齐）。
  static const List<String> _reasons = [
    'SPAM',
    'FRAUD',
    'HARASSMENT',
    'ILLEGAL_CONTENT',
    'IMPERSONATION',
    'OTHER',
  ];

  /// 发起举报。[targetType] ∈ USER|PRIVATE_MESSAGE|GROUP_MESSAGE|GROUP，[targetId] 为对应目标 ID。
  static Future<void> report({
    required String targetType,
    required String targetId,
  }) async {
    if (targetId.isEmpty) return;

    final reason = await AppDialog.bottomSheet<String>(
      title: 'risk.pick_reason'.tr,
      actions: _reasons
          .map((r) => BottomSheetAction<String>(
                label: 'risk.reason.$r'.tr,
                value: r,
              ))
          .toList(),
    );
    if (reason == null) return;

    // 说明可空：取消（返回 null）才中止，空串照常提交
    final description = await AppDialog.input(
      title: 'risk.report'.tr,
      hintText: 'risk.description_hint'.tr,
      allowEmpty: true,
      maxLines: 3,
      maxLength: 200,
    );
    if (description == null) return;

    final body = <String, dynamic>{
      'requestId': const Uuid().v4(),
      'targetType': targetType,
      'targetId': targetId,
      'reason': reason,
      if (description.isNotEmpty) 'description': description,
    };

    final res = await ApiService.to.submitReport(body);
    Get.snackbar(
      'info'.tr,
      res.isSuccess ? 'risk.report_ok'.tr : 'risk.report_failed'.tr,
      snackPosition: SnackPosition.BOTTOM,
    );
  }
}
