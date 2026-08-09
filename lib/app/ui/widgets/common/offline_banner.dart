import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../services/network_service.dart';

/// 离线提示条。
///
/// 断网时如果什么都不说，用户看到的只是「消息一直转圈/一直有个时钟」，会以为 App 卡了。
/// 明确告诉他「网络不可用，消息会在恢复后自动发送」，比让他自己猜要好得多。
///
/// 区分两种离线：
/// - 链路都没有（飞行模式/无信号）→「网络不可用」
/// - 链路在但后端不通（连了个上不了网的 WiFi / 服务端挂了）→「无法连接服务器」
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final network = Get.find<NetworkService>();

    return Obx(() {
      if (network.isOnline.value) return const SizedBox.shrink();

      final noLink = !network.hasConnection.value;
      final text = noLink ? 'offline.no_network'.tr : 'offline.no_server'.tr;

      return Material(
        color: AppColors.warning,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSizes.spacing16,
              vertical: AppSizes.spacing8,
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_off, size: 16, color: Colors.white),
                const SizedBox(width: AppSizes.spacing8),
                Expanded(
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppSizes.font12,
                    ),
                  ),
                ),
                // 手动重试：不想干等自动轮询的用户可以立刻复核一次
                GestureDetector(
                  onTap: () => network.refresh(force: true),
                  child: Text(
                    'retry'.tr,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppSizes.font12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
