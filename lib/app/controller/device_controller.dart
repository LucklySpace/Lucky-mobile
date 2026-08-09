import 'package:flutter_im/app/core/auth/session_user_mixin.dart';
import 'package:flutter_im/app/core/base/base_controller.dart';
import 'package:get/get.dart';

import '../../config/app_config.dart';
import '../models/online_device.dart';

/// 「已登录设备」。
///
/// 设备清单不落库：唯一事实源是服务端的在线注册表，表达「此刻还连着的端」——
/// 对端断网/杀进程后即消失，故没有本地缓存，每次进页面重新拉。
class DeviceController extends BaseController with SessionUserMixin {
  final devices = <OnlineDevice>[].obs;

  /// 除本机外还在线的设备数（会话列表顶部「已登录 N 台其他设备」用）
  int get otherDeviceCount => devices.where((d) => !d.current).length;

  AuthEventSubscription? _authSubscription;

  @override
  void onInit() {
    super.onInit();
    // 本控制器是 permanent 的，onInit 跑在**登录之前**——此时 userId 还是空，
    // 直接 fetchDevices() 会空转返回，之后再没人拉 → 会话列表顶部的横幅永远不出现。
    // 故绑登录事件：启动时已登录会立刻触发，登录成功后也会触发。
    _authSubscription = bindAuthEvents(
      onSessionReady: (_) => fetchDevices(),
      onSessionCleared: devices.clear,
    );
  }

  @override
  void onClose() {
    _authSubscription?.cancel();
    super.onClose();
  }

  Future<void> fetchDevices() async {
    if (userId.value.isEmpty) return;
    isLoading.value = true;
    try {
      final response = await apiService.getDeviceList({
        'userId': userId.value,
        // 传本端类型，服务端据此标「本机」——本机不给踢，避免在这里把自己踢下线
        'deviceType': AppConfig.deviceType,
      });
      handleApiResponse(response, onSuccess: (data) {
        final raw = data['devices'];
        devices.value = raw is List
            ? raw
                .whereType<Map>()
                .map((e) => OnlineDevice.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : <OnlineDevice>[];
      }, silent: true);
    } catch (e) {
      // 失败保留上次结果：清空会被误读成「没有其他设备在线」
      Get.log('⚠️ 获取设备列表失败: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// 踢掉某一端。只能踢自己的设备，且本机不可踢（UI 已隐藏入口）。
  Future<bool> logoutDevice(OnlineDevice device) async {
    if (userId.value.isEmpty || device.current) return false;
    final response = await apiService.logoutDevice({
      'userId': userId.value,
      'deviceType': device.deviceType,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) => success = true);
    if (success) {
      // 踢出经 MQ 投到该端所在 connect 节点后才断开，注册表清理有延迟；
      // 立刻重拉大概率仍能看到它，故略等一拍。
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await fetchDevices();
    }
    return success;
  }
}
