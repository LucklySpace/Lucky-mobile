import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../utils/date.dart';
import '../../../api/api_service.dart';
import '../../../models/risk_punishment.dart';
import '../../widgets/dialog/app_dialog.dart';

/// 账号限制页：展示本账号收到的处罚，并允许对未申诉的记录发起申诉。
///
/// 数据来自 GET /api/v1/risk/punishments/mine（身份由网关从 token 取）。
/// 入口在「设置-账号」分组，受 appeal 开关 gate。
class PunishmentPage extends StatefulWidget {
  const PunishmentPage({super.key});

  @override
  State<PunishmentPage> createState() => _PunishmentPageState();
}

class _PunishmentPageState extends State<PunishmentPage> {
  List<RiskPunishment> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await ApiService.to.myPunishments();
    if (!mounted) return;
    setState(() {
      _items = res.data ?? [];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('risk.my_punishments'.tr),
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
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _items.isEmpty
              ? _buildEmptyState()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSizes.spacing16,
                      vertical: AppSizes.spacing12,
                    ),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: AppSizes.spacing12),
                    itemBuilder: (_, index) => _buildCard(_items[index]),
                  ),
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.verified_user_outlined,
              size: 72, color: AppColors.themed.textHint.withValues(alpha: 0.4)),
          const SizedBox(height: AppSizes.spacing16),
          Text(
            'risk.punishments_empty'.tr,
            style: TextStyle(
                fontSize: AppSizes.font15, color: AppColors.themed.textHint),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(RiskPunishment item) {
    final expireText = item.isPermanent
        ? 'risk.permanent'.tr
        : '${'risk.expires_at'.tr}: ${DateUtil.formatDate(DateTime.fromMillisecondsSinceEpoch(item.expireTimeEpochMillis!), 'yyyy-MM-dd hh:mm')}';

    return Container(
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius12),
      ),
      padding: const EdgeInsets.all(AppSizes.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  item.punishmentType,
                  style: TextStyle(
                    fontSize: AppSizes.font16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.themed.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSizes.spacing8),
              _statusChip(item.appealStatus),
            ],
          ),
          if (item.reason.isNotEmpty) ...[
            const SizedBox(height: AppSizes.spacing8),
            Text(
              item.reason,
              style: TextStyle(
                fontSize: AppSizes.font14,
                color: AppColors.themed.textSecondary,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: AppSizes.spacing8),
          Text(
            expireText,
            style: TextStyle(
              fontSize: AppSizes.font13,
              color: AppColors.themed.textHint,
            ),
          ),
          if (item.canAppeal) ...[
            const SizedBox(height: AppSizes.spacing12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _appeal(item),
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.themed.pageBackground,
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSizes.spacing16),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSizes.radius16)),
                ),
                child: Text('risk.appeal'.tr,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    // 审核中/驳回用警示色，通过用主色，未申诉用中性色
    final Color color;
    switch (status) {
      case 'APPROVED':
        color = AppColors.primary;
        break;
      case 'REJECTED':
        color = AppColors.error;
        break;
      case 'PENDING':
        color = AppColors.warning;
        break;
      default:
        color = AppColors.themed.textHint;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSizes.radius16),
      ),
      child: Text(
        'risk.status.$status'.tr,
        style: TextStyle(
            fontSize: 12, color: color, fontWeight: FontWeight.w500),
      ),
    );
  }

  Future<void> _appeal(RiskPunishment item) async {
    // 申诉理由必填（默认 allowEmpty:false → 空输入时确认置灰）
    final reason = await AppDialog.input(
      title: 'risk.appeal'.tr,
      hintText: 'risk.appeal_reason'.tr,
      maxLines: 3,
      maxLength: 200,
    );
    if (reason == null || reason.isEmpty) return;

    final res = await ApiService.to.submitAppeal({
      'requestId': const Uuid().v4(),
      'punishmentId': item.id,
      'reason': reason,
    });
    if (!mounted) return;
    Get.snackbar(
      'info'.tr,
      res.isSuccess ? 'risk.appeal_ok'.tr : 'risk.appeal_failed'.tr,
      snackPosition: SnackPosition.BOTTOM,
    );
    if (res.isSuccess) await _load();
  }
}
