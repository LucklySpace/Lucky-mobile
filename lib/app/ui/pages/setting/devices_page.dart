import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/device_controller.dart';
import '../../../models/online_device.dart';
import '../../widgets/dialog/app_dialog.dart';

/// 「已登录设备」（对标微信）。
///
/// 列的是**此刻还连着的端**，不是历史登录记录：对端断网/杀进程后即消失，故提供下拉刷新。
/// 注册表按设备分组存、每组至多一台，所以这里最多 3 条（手机/电脑/网页），
/// 且没有「Dennis 的 MacBook Pro」这类设备名——客户端尚未上报稳定设备标识。
class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.put(DeviceController())..fetchDevices();

    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('device.title'.tr),
        centerTitle: true,
      ),
      body: Obx(() {
        if (controller.isLoading.value && controller.devices.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        return RefreshIndicator(
          onRefresh: controller.fetchDevices,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: AppSizes.spacing8),
            children: [
              if (controller.devices.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSizes.spacing32),
                  child: Center(
                    child: Text(
                      'device.empty'.tr,
                      style: TextStyle(color: AppColors.themed.textHint),
                    ),
                  ),
                )
              else
                ...controller.devices
                    .map((d) => _DeviceTile(device: d, controller: controller)),
            ],
          ),
        );
      }),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  final OnlineDevice device;
  final DeviceController controller;

  const _DeviceTile({required this.device, required this.controller});

  IconData get _icon {
    switch (device.deviceGroup.toUpperCase()) {
      case 'MOBILE':
        return Icons.phone_iphone;
      case 'DESKTOP':
        return Icons.desktop_mac_outlined;
      default:
        return Icons.language;
    }
  }

  String get _subtitle {
    final loginTime = device.loginTime;
    final group = device.groupLabelKey.tr;
    if (loginTime == null) return group;
    final at = DateFormat('MM-dd HH:mm')
        .format(DateTime.fromMillisecondsSinceEpoch(loginTime));
    return '$group · ${'device.login_at'.trParams({'time': at})}';
  }

  Future<void> _confirmLogout() async {
    final ok = await AppDialog.confirm(
      title: 'device.logout_confirm_title'.tr,
      content: 'device.logout_confirm_content'
          .trParams({'name': device.typeLabelKey.tr}),
    );
    if (ok != true) return;
    final success = await controller.logoutDevice(device);
    if (success) {
      Get.log('✅ Sign-out request sent');
      // Get.snackbar(
      //   'device.logout_sent_title'.tr,
      //   'device.logout_sent_content'.trParams({'name': device.typeLabelKey.tr}),
      // );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing12, vertical: AppSizes.spacing6),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius8),
      ),
      child: ListTile(
        leading: Icon(
          _icon,
          color: AppColors.primary,
        ),
        title: Row(
          children: [
            Flexible(child: Text(device.typeLabelKey.tr)),
            if (device.current) ...[
              const SizedBox(width: AppSizes.spacing10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppSizes.radius4),
                ),
                child: Text(
                  'device.current'.tr,
                  style: const TextStyle(
                      fontSize: AppSizes.font10, color: AppColors.primary),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(_subtitle),
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        // 本机不给踢：要退出本机走「退出登录」，避免在这里把自己踢下线
        trailing: device.current
            ? null
            : TextButton(
                onPressed: _confirmLogout,
                child: Text('device.logout'.tr,
                    style: const TextStyle(color: Colors.redAccent)),
              ),
      ),
    );
  }
}
