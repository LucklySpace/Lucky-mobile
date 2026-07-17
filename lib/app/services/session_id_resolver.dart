import 'package:get/get.dart';

import '../api/api_service.dart';
import '../controller/user_controller.dart';
import '../models/chats.dart';
import 'message_normalizer.dart';
import '../../utils/session_id_cache.dart';

/// 解析 chatId → sessionId（缓存优先，缺失时从服务端补全）
class SessionIdResolver {
  SessionIdResolver._();

  static Future<String?> resolve(Chats chat, String ownerId) async {
    final cached = SessionIdCache.get(chat.chatId);
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final uid = _resolveOwnerId(ownerId);
    if (uid.isEmpty) return null;

    final api = Get.find<ApiService>();

    final listResponse = await api.getChatList({
      'ownerId': _parseId(uid),
      'sequence': 0,
    });
    if (listResponse.isSuccess && listResponse.data != null) {
      for (final item in listResponse.data!) {
        if (item.chatId == chat.chatId) {
          final resolved = SessionIdCache.get(chat.chatId);
          if (resolved != null && resolved.isNotEmpty) {
            return resolved;
          }
        }
      }
    }

    if (chat.toId.isEmpty || MessageNormalizer.isSameUser(chat.toId, uid)) {
      Get.log('⚠️ 跳过无效会话 sessionId 解析: chatId=${chat.chatId}, toId=${chat.toId}');
      return null;
    }

    final createResponse = await api.createChat({
      'ownerId': _parseId(uid),
      'toId': _parseId(chat.toId),
      'chatType': chat.chatType,
    });
    if (createResponse.isSuccess && createResponse.data != null) {
      return SessionIdCache.get(chat.chatId);
    }

    return SessionIdCache.get(chat.chatId);
  }

  static String _resolveOwnerId(String ownerId) {
    if (ownerId.isNotEmpty) return ownerId;
    try {
      return Get.find<UserController>().userId.value;
    } catch (_) {
      return '';
    }
  }

  static dynamic _parseId(String value) => int.tryParse(value) ?? value;
}
