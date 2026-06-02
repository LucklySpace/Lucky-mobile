import 'package:get/get.dart';

import '../../../constants/app_message.dart';
import '../../../routes/app_routes.dart';
import '../../../utils/chat_preview_text.dart';
import '../../core/auth/session_user_mixin.dart';
import '../../core/base/base_controller.dart';
import '../../database/app_database.dart';
import '../../models/chats.dart';
import '../../models/message_receive.dart';
import '../../services/event_bus_service.dart';
import '../../services/message_normalizer.dart';

/// 聊天控制器基类，提供聊天模块共享的数据库访问、会话持久化和消息工具方法
abstract class ChatBaseController extends BaseController with SessionUserMixin {
  final AppDatabase db = Get.find<AppDatabase>();
  final EventBus eventBus = Get.find<EventBus>();

  static const int successCode = 200;

  bool ensureUserId() => ensureLoggedIn();

  static dynamic parseId(String value) => int.tryParse(value) ?? value;

  Future<void> saveChatLocally(Chats chat) async {
    if (chat.chatId.isEmpty) {
      Get.log('⚠️ 跳过保存无效会话: chatId 为空');
      return;
    }
    normalizeChatPreview(chat);
    await db.chatsDao.insertOrUpdate(chat);
  }

  static void normalizeChatPreview(Chats chat) {
    chat.message = ChatPreviewText.parse(
      chat.message,
      messageContentType: chat.messageContentType,
    );
  }

  bool isSingleMessage(IMessage message) =>
      message.messageType == MessageType.singleMessage.code;

  bool isGroupMessage(IMessage message) =>
      message.messageType == MessageType.groupMessage.code;

  String? getMessageTargetId(IMessage message) =>
      MessageNormalizer.resolveTargetId(message, userId.value);

  // ==================== 页面导航 ====================

  void openSearch() => Get.toNamed('${Routes.HOME}${Routes.SEARCH}');
  void openScan() => Get.toNamed('${Routes.HOME}${Routes.SCAN}');
  void openAddFriend() => Get.toNamed('${Routes.HOME}${Routes.ADD_FRIEND}');
}
