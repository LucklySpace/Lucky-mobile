import 'package:flutter_im/app/controller/wallet_controller.dart';
import 'package:flutter_im/app/services/nfc_service.dart';
import 'package:get/get.dart';

import '../app/api/api_service.dart';
import '../config/app_config.dart';
import '../app/controller/device_controller.dart';
import '../app/controller/chat_controller.dart';
import '../app/controller/contact_controller.dart';
import '../app/controller/home_controller.dart';
import '../app/controller/login_controller.dart';
import '../app/controller/search_controller.dart';
import '../app/controller/sticker_controller.dart';
import '../app/controller/user_controller.dart';
import '../app/services/call_signaling_service.dart';
import '../app/services/event_bus_service.dart';
import '../app/services/livekit_call_service.dart';
import '../app/services/network_service.dart';
import '../app/services/notification_service.dart';
import '../app/services/push_notification_service.dart';
import '../app/services/download_service.dart';
import '../app/services/upload_service.dart';
import '../app/services/websocket_service.dart';

class AppAllBinding extends Bindings {
  @override
  void dependencies() {
    Get.put(EventBus()); // 注入事务总线
    Get.put(ApiService()); // ✅ 这里注入 HttpService
    Get.put(WebSocketService()); // ✅ 注入 websocket
    Get.put(NetworkService()); // 网络状态（离线队列依赖它）
    Get.put(UploadService()); // 文件上传（identifier = 内容 md5）
    Get.put(DownloadService()); // 文件下载（断点续传：.part + Range）
    Get.put(CallSignalingService()); // im-live /live 通话信令
    Get.put(LiveKitCallService()); // LiveKit 媒体后端（后端默认 provider）
    Get.put(NfcService(), permanent: true);
    Get.put(LocalNotificationService());
    // 离线系统推送（FCM/APNs）。Firebase 原生配置未就绪时自动降级为 no-op，见 PushNotificationService。
    Get.put(PushNotificationService());

    // Get.put(MessageNotificationService());

    // UserController 须先于依赖 userId 的控制器完成注册
    Get.put(UserController(), permanent: true);
    Get.put(ContactController(), permanent: true);
    Get.put(ChatController(), permanent: true);
    Get.put(HomeController(), permanent: true);
    Get.put(StickerController(), permanent: true);
    // 会话列表顶部的「已登录 N 台其他设备」横幅要用它，故常驻；
    // 设备清单是在线态、不落库，onInit 里首拉一次，之后按需刷新。
    Get.put(DeviceController(), permanent: true);

    // 钱包功能默认关闭（im-wallet 服务在 lucky-cloud 里不存在，见 AppConfig.walletEnabled）。
    // 常驻注册的话它 onInit 里就会去请求那个不存在的服务，白白报错。
    if (AppConfig.walletEnabled) {
      Get.put(WalletController(), permanent: true);
    }

    Get.put(SearchController());
    Get.put(LoginController());
  }
}
