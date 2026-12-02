import 'dart:async';

import 'package:get/get.dart';

import '../../../config/backend_reachability.dart';
import '../../../constants/app_message.dart';
import '../../../exceptions/app_exception.dart';
import '../../../routes/app_routes.dart';
import '../../core/handlers/error_handler.dart';
import '../../models/chats.dart';
import '../../models/friend.dart';
import '../../models/message_receive.dart';
import '../../services/message_normalizer.dart';
import '../../services/message_store.dart';
import '../../../utils/chat_preview_text.dart';
import '../../../utils/session_id_cache.dart';
import 'chat_base_controller.dart';

/// 聊天会话控制器
///
/// 职责：
/// - 管理会话列表（CRUD）
/// - 处理会话的创建、更新、删除
/// - 切换当前会话
/// - 同步会话数据
///
/// 设计原则：
/// - 单一职责：只负责会话管理，不涉及消息操作
/// - 接口隔离：提供最小必要的公共接口
/// - 依赖注入：通过构造函数注入依赖
class ChatSessionController extends ChatBaseController {
  // ==================== 响应式状态 ====================

  /// 会话列表
  final RxList<Chats> chatList = <Chats>[].obs;

  /// 当前选中的会话
  final Rx<Chats?> currentChat = Rx<Chats?>(null);

  // ==================== 公共方法 ====================

  /// 初始化会话列表
  ///
  /// 从本地数据库加载所有会话并按时间排序
  Future<void> fetchChats() async {
    if (!ensureUserId()) return;

    try {
      isLoading.value = true;
      chatList.clear();

      // 从本地数据库加载会话列表
      final chats = await db.chatsDao.getAllChats(userId.value);

      if (chats != null && chats.isNotEmpty) {
        final validChats = chats.where((chat) {
          if (chat.chatType == MessageType.singleMessage.code &&
              MessageNormalizer.isSameUser(chat.toId, userId.value)) {
            Get.log('⚠️ 跳过无效自聊会话: chatId=${chat.chatId}');
            return false;
          }
          return true;
        }).toList();

        for (final chat in validChats) {
          final raw = chat.message;
          ChatBaseController.normalizeChatPreview(chat);
          // 预览缺失（服务端 chat/list 未下发、或同步未回填）时，以最新一条本地消息自愈——
          // 本地有消息就不该在列表里显示空白「最后一条消息」。
          if (chat.message == null || chat.message!.isEmpty) {
            await _backfillPreviewFromLocal(chat);
          }
          if (raw != chat.message) {
            await saveChatLocally(chat);
          }
        }
        chatList.addAll(validChats);
        sortChatList();
        Get.log('✅ 已加载 ${validChats.length} 个会话');
      } else {
        Get.log('📭 暂无会话记录');
      }
    } catch (e) {
      ErrorHandler.handle(AppException('加载聊天列表失败', details: e));
    } finally {
      isLoading.value = false;
    }
  }

  /// 设置当前会话
  ///
  /// 参数：
  /// - [chat] 要设置的会话
  ///
  /// 功能：
  /// - 切换当前会话
  /// - 标记消息已读
  /// - 触发消息加载回调
  Future<void> setCurrentChat(Chats chat) async {
    currentChat.value = chat;

    // 先触发消息加载（本地 DB，快）：与页面过渡动画并行填充首屏，**不被下面的网络已读上报阻塞**。
    // 此前 onChatChanged 排在 await readChat 之后，导致「进会话先看到旧会话消息 → 网络返回后
    // 清空闪一帧 → 再填新消息」的三段跳；提前后过渡一开始列表就从本地 DB 填充。
    onChatChanged?.call(chat);

    // 未读清零：本地即时落库 + 列表视觉反馈（本地写很快，保留 await 保证一致）
    chat.unread = 0;
    await db.chatsDao.updateChat(chat);
    chatList.refresh();

    if (!ensureUserId()) return;

    // 已读回执上报服务端：fire-and-forget，网络往返绝不拖慢进会话（失败仅静默记录）
    unawaited(_reportChatRead(chat));
  }

  /// 向服务端上报会话已读（异步，失败不影响本地体验）。
  Future<void> _reportChatRead(Chats chat) async {
    try {
      final res = await apiService.readChat({
        'ownerId': ChatBaseController.parseId(userId.value),
        'toId': ChatBaseController.parseId(chat.toId),
        'chatType': chat.chatType,
        'sequence': chat.sequence,
      });
      if (!res.isSuccess) {
        throw BusinessException(res.message);
      }
    } catch (e) {
      ErrorHandler.handle(
        AppException('标记消息已读失败', details: e),
        silent: true,
      );
    }
  }

  /// 根据好友设置当前会话
  ///
  /// 参数：
  /// - [friend] 好友信息
  ///
  /// 返回：
  /// - 是否成功设置会话
  Future<bool> setCurrentChatByFriend(Friend friend) async {
    if (!ensureUserId()) return false;

    try {
      final chats = chatList
          .where((c) => c.ownerId == userId.value && c.toId == friend.friendId)
          .toList();
      if (chats.isNotEmpty) {
        await setCurrentChat(chats.first);
        return true;
      }

      final res = await apiService.createChat({
        'chatType': MessageType.singleMessage.code,
        'ownerId': userId.value,
        'toId': friend.friendId,
      });

      if (res.isSuccess && res.data != null && res.data!.chatId.isNotEmpty) {
        final chat = res.data!;
        await saveChatLocally(chat);
        chatList.add(chat);
        await setCurrentChat(chat);
        return true;
      } else {
        throw BusinessException(
            res.message.isNotEmpty ? res.message : '创建会话失败');
      }
    } catch (e) {
      showError('创建会话失败: $e');
      return false;
    }
  }

  /// 删除会话
  ///
  /// 参数：
  /// - [chat] 要删除的会话
  Future<void> removeChat(Chats chat) async {
    try {
      chatList.remove(chat);
      await db.chatsDao.deleteChat(chat.id);
    } catch (e) {
      ErrorHandler.handle(AppException('删除聊天失败', details: e));
    } finally {
      await fetchChats();
    }
  }

  /// 创建或更新会话
  ///
  /// 参数：
  /// - [dto] 消息数据
  /// - [targetId] 目标ID（对方ID或群组ID）
  /// - [isMe] 是否为自己发送的消息
  Future<void> handleCreateOrUpdateChat(
    IMessage dto,
    String targetId,
    bool isMe, {
    bool fromHistorySync = false,
  }) async {
    if (!ensureUserId()) return;

    final chats = await db.chatsDao.getChatByOwnerIdAndToId(
      userId.value,
      targetId,
    );

    if (chats != null && chats.isNotEmpty) {
      await _updateChat(
        chats.first,
        dto,
        isMe,
        fromHistorySync: fromHistorySync,
      );
    } else if (!fromHistorySync) {
      await _createChat(userId.value, targetId, dto);
    }
  }

  /// 按目标 ID 查找本地会话
  Future<Chats?> findChatByTargetId(String targetId, int chatType) async {
    final cached = chatList.where(
      (c) => c.toId == targetId && c.chatType == chatType,
    );
    if (cached.isNotEmpty) return cached.first;

    final rows =
        await db.chatsDao.getChatByOwnerIdAndToId(userId.value, targetId);
    if (rows != null && rows.isNotEmpty) {
      return rows.firstWhere((c) => c.chatType == chatType,
          orElse: () => rows.first);
    }
    return null;
  }

  /// 跳转到聊天详情页
  void changeCurrentChat(Chats chat) {
    setCurrentChat(chat);
    Get.toNamed('${Routes.HOME}${Routes.MESSAGE}');
  }

  /// 更新草稿
  ///
  /// 参数：
  /// - [chatId] 会话ID
  /// - [draft] 草稿内容
  Future<void> updateDraft(String chatId, String? draft) async {
    final index = chatList.indexWhere((c) => c.chatId == chatId);
    if (index != -1) {
      final chat = chatList[index];
      if (chat.draft == draft) return;

      chat.draft = draft;
      await db.chatsDao.updateChat(chat);
      chatList[index] = chat;
      chatList.refresh();
      Get.log('📝 更新草稿 [$chatId]: $draft');
    }
  }

  /// 更新会话设置（免打扰、置顶），先同步服务端再写本地
  ///
  /// 返回是否同步成功；失败时调用方应回滚 UI 状态
  Future<bool> updateChatSettings(
    Chats chat, {
    bool? isMute,
    bool? isTop,
  }) async {
    if (isMute == null && isTop == null) {
      return true;
    }

    if (!ensureUserId()) {
      return false;
    }

    final payload = <String, dynamic>{
      'ownerId': ChatBaseController.parseId(userId.value),
      'toId': ChatBaseController.parseId(chat.toId),
      'chatType': chat.chatType,
    };

    final sessionId = SessionIdCache.get(chat.chatId);
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['sessionId'] = ChatBaseController.parseId(sessionId);
    }
    if (isMute != null) {
      payload['isMute'] = isMute ? 1 : 0;
    }
    if (isTop != null) {
      payload['isTop'] = isTop ? 1 : 0;
    }

    try {
      final response = await apiService.updateChatSettings(payload);
      if (!response.isSuccess || response.data == null) {
        Get.log('❌ 更新会话设置失败: ${response.message}');
        return false;
      }

      final updated = response.data!;
      if (isMute != null) {
        chat.isMute = updated.isMute;
      }
      if (isTop != null) {
        chat.isTop = updated.isTop;
      }
    } catch (e) {
      ErrorHandler.handle(
        AppException('更新会话设置失败', details: e),
        silent: true,
      );
      return false;
    }

    await db.chatsDao.updateChat(chat);

    final index = chatList.indexWhere((c) => c.chatId == chat.chatId);
    if (index != -1) {
      chatList[index] = chat;
    }
    if (isTop != null) {
      sortChatList();
    } else {
      chatList.refresh();
    }
    return true;
  }

  /// 清空聊天记录：同步服务端未读/已读游标，并清除本地消息与摘要
  Future<bool> clearChatHistory(Chats chat) async {
    if (!ensureUserId()) return false;

    final payload = <String, dynamic>{
      'ownerId': ChatBaseController.parseId(userId.value),
      'toId': ChatBaseController.parseId(chat.toId),
      'chatType': chat.chatType,
    };
    final sessionId = SessionIdCache.get(chat.chatId);
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['sessionId'] = ChatBaseController.parseId(sessionId);
    }

    try {
      final response = await apiService.clearChatHistory(payload);
      if (!response.isSuccess) {
        Get.log('❌ 清空聊天记录失败: ${response.message}');
        return false;
      }
    } catch (e) {
      ErrorHandler.handle(
        AppException('清空聊天记录失败', details: e),
        silent: true,
      );
      return false;
    }

    // 一律走 MessageStore：它保证基表与全文索引同进同退（含两者的删除顺序）
    await MessageStore.clearConversation(
      db,
      ownerId: userId.value,
      conversationId: chat.toId,
      messageType: chat.chatType,
    );

    chat
      ..message = null
      ..messageContentType = null
      ..unread = 0;

    await db.chatsDao.updateChat(chat);

    final index = chatList.indexWhere((c) => c.chatId == chat.chatId);
    if (index != -1) {
      chatList[index] = chat;
      chatList.refresh();
    }

    if (currentChat.value?.chatId == chat.chatId) {
      currentChat.value = index != -1 ? chatList[index] : chat;
    }
    return true;
  }

  /// 打开群聊会话
  Future<void> openGroupChat(String groupId,
      {String? name, String? avatar}) async {
    if (!ensureUserId()) return;

    final existing = chatList.where(
      (c) => c.toId == groupId && c.chatType == MessageType.groupMessage.code,
    );
    if (existing.isNotEmpty) {
      // 先同步激活会话（设 currentChat + 触发本地消息加载）再立即导航，网络已读上报在 setCurrentChat
      // 内部异步进行 —— 消除此前「await 整条链路（网络+DB）才导航」导致的「点了没反应」。
      unawaited(setCurrentChat(existing.first));
      Get.toNamed('${Routes.HOME}${Routes.MESSAGE}');
      return;
    }

    // 首次进群：会话尚不存在，须先经网络创建才有可打开的会话（此路径不可避免地依赖网络）。
    final res = await apiService.createChat({
      'chatType': MessageType.groupMessage.code,
      'ownerId': userId.value,
      'toId': groupId,
    });

    if (res.isSuccess && res.data != null && res.data!.chatId.isNotEmpty) {
      final chat = res.data!;
      if (name != null && name.isNotEmpty) {
        chat.name = name;
      }
      if (avatar != null && avatar.isNotEmpty) {
        chat.avatar = avatar;
      }
      await saveChatLocally(chat);
      chatList.insert(0, chat);
      unawaited(setCurrentChat(chat));
      Get.toNamed('${Routes.HOME}${Routes.MESSAGE}');
    } else {
      throw BusinessException(
          res.message.isNotEmpty ? res.message : '创建群聊会话失败');
    }
  }

  // ==================== 私有方法 ====================

  /// 会话预览缺失时，用**最新一条本地消息**回填预览（不改 sequence/messageTime 等排序键）。
  ///
  /// 服务端 `chat/list` 未下发「最后一条消息」预览，或会话记录序号与消息历史不一致导致同步未回填时，
  /// 客户端以本地消息为准自愈——本地明明有消息，列表就不该显示空白预览。
  Future<void> _backfillPreviewFromLocal(Chats chat) async {
    IMessage? dto;
    if (chat.chatType == MessageType.groupMessage.code) {
      final rows =
          await db.groupMessageDao.getMessagesByPage(userId.value, chat.toId, 1, 0);
      if (rows != null && rows.isNotEmpty) dto = IMessage.fromGroupMessage(rows.first);
    } else {
      final rows =
          await db.singleMessageDao.getMessagesByPage(userId.value, chat.toId, 1, 0);
      if (rows != null && rows.isNotEmpty) dto = IMessage.fromSingleMessage(rows.first);
    }
    if (dto == null) return;
    chat
      ..message = ChatPreviewText.parse(
        MessageNormalizer.previewText(dto),
        messageContentType: dto.messageContentType,
      )
      ..messageContentType = dto.messageContentType;
    if (chat.messageTime == 0) chat.messageTime = dto.messageTime;
  }

  /// 更新现有会话
  Future<void> _updateChat(
    Chats chat,
    IMessage dto,
    bool isMe, {
    bool fromHistorySync = false,
  }) async {
    final isNewer = dto.sequence > chat.sequence ||
        (dto.sequence == chat.sequence && dto.messageTime >= chat.messageTime);
    // 会话本地已有消息、却没有预览时也补一次：服务端 chat/list 未下发「最后一条消息」预览，
    // 或会话记录序号 ≥ 消息序号致 isNewer 恒假，都不该让列表「最后一条消息」空白。
    // 历史同步传入的 dto 即该会话最新一条（见 _syncHistoryForChat 的 _latestMessage）。
    final previewMissing = chat.message == null || chat.message!.isEmpty;

    if (isNewer) {
      chat
        ..message = ChatPreviewText.parse(
          MessageNormalizer.previewText(dto),
          messageContentType: dto.messageContentType,
        )
        ..messageContentType = dto.messageContentType
        ..sequence = dto.sequence
        ..messageTime = dto.messageTime;
    } else if (previewMissing) {
      // 只补预览，不动排序键（sequence/messageTime 保持服务端权威，避免影响列表顺序）
      chat
        ..message = ChatPreviewText.parse(
          MessageNormalizer.previewText(dto),
          messageContentType: dto.messageContentType,
        )
        ..messageContentType = dto.messageContentType;
    }

    if (!fromHistorySync) {
      chat.unread = !isMe && currentChat.value?.chatId != chat.chatId
          ? chat.unread + 1
          : chat.unread;
      // 自己发出「文本」消息 = 草稿已消费，清掉草稿态（草稿本就是未发送的文本；
      // 发图片/表情/语音不动文字草稿，与主流 IM 一致）。
      // 否则发送流程会把 DB 里的旧草稿随会话一起塞回列表，和输入框清空时的
      // updateDraft(null) 抢跑（未 await），导致「发完消息还挂着 [草稿]」。
      if (isMe && dto.messageContentType == MessageContentType.text.code) {
        chat.draft = null;
      }
    }

    await db.chatsDao.updateChat(chat);

    // 局部更新替代每条消息全量 sort+refresh：会话列表已按 (isTop,messageTime) 有序，一条消息
    // 至多让**一个**会话移位。不在内存表时兜底全量；顺序不变时就地替换；变新时按序定点
    // remove+insert。均为 O(n) 且只触发受影响项的响应式更新，省掉 O(n log n) 排序与整表 refresh。
    final index = chatList.indexWhere((c) => c.id == chat.id);
    if (index == -1) {
      chatList.add(chat);
      sortChatList();
    } else if (!isNewer) {
      chatList[index] = chat; // messageTime 未变 → 位置不变，仅刷新预览/未读等字段
    } else {
      chatList.removeAt(index);
      chatList.insert(_sortedInsertIndex(chat), chat);
    }

    if (!fromHistorySync) {
      await onMessageReceived?.call(dto, chat);
    }
  }

  /// 创建新会话
  Future<void> _createChat(String ownerId, String id, IMessage dto) async {
    if (dto.messageType == MessageType.singleMessage.code &&
        MessageNormalizer.isSameUser(id, ownerId)) {
      Get.log('⚠️ 忽略与自己创建单聊会话: ownerId=$ownerId, toId=$id');
      return;
    }

    final res = await apiService.createChat({
      'chatType': dto.messageType,
      'ownerId': ownerId,
      'toId': id,
    });

    if (res.isSuccess && res.data != null && res.data!.chatId.isNotEmpty) {
      final chat = res.data!
        ..message = ChatPreviewText.parse(
          MessageNormalizer.previewText(dto),
          messageContentType: dto.messageContentType,
        )
        ..messageContentType = dto.messageContentType
        ..messageTime = dto.messageTime;
      if (chat.ownerId == userId.value) {
        await saveChatLocally(chat);
        chatList.add(chat);
        sortChatList();
      }
      await onMessageReceived?.call(dto, chat);
    } else {
      Get.log('❌ 获取会话失败: ${res.message}');
    }
  }

  /// 从服务器同步会话列表。
  ///
  /// [full] = true 时全量重拉（sequence=0）：「改群名 / 改备注」这类变更**不会 bump 会话
  /// sequence**（它只随新消息推进），增量按 `sequence > 游标` 过滤天然拿不到，只能全量。
  /// 会话标题由服务端按「我的备注 > 公共名」解析后给出，故必须回服务端——
  /// 读本地库（[fetchChats]）拿到的还是旧名字。
  Future<void> syncFromServer({bool full = false}) async {
    if (!ensureLoggedIn(showMessage: false)) return;

    try {
      final unreachable = await BackendReachability.unreachableMessage();
      if (unreachable != null) {
        Get.log('⚠️ 会话同步跳过: $unreachable');
        return;
      }

      final lastChat =
          full ? null : await db.chatsDao.getLastChat(userId.value);
      final response = await apiService.getChatList({
        'ownerId': userId.value,
        'sequence': lastChat?.sequence ?? 0,
      });

      handleApiResponse(response, onSuccess: (data) async {
        if (data.isEmpty) return;

        for (final chat in data) {
          if (chat.chatId.isEmpty) continue;
          if (chat.chatType == MessageType.singleMessage.code &&
              MessageNormalizer.isSameUser(chat.toId, userId.value)) {
            continue;
          }
          final existing = await db.chatsDao
              .getChatByOwnerIdAndToId(userId.value, chat.toId);
          if (existing != null && existing.isNotEmpty) {
            chat.draft = existing.first.draft;
          }
          await saveChatLocally(chat);
        }
        Get.log('✅ 会话同步完成: ${data.length} 条');
        await fetchChats();
      }, silent: true);
    } catch (e) {
      Get.log('⚠️ 会话同步失败: $e');
    }
  }

  /// 应用服务端下发的已读游标（WS 211 READ_CURSOR_UPDATED）。
  ///
  /// data 契约（见 im-business `ChatServiceImpl`）：
  /// `{sessionId, toId, chatType, readSeq, unread, timestamp}`。
  /// chatType 用消息信封码（1000 单聊 / 1001 群聊），与 [Chats.chatType] 同一口径。
  Future<void> applyReadCursor(dynamic data) async {
    if (data is! Map) return;
    final payload = Map<String, dynamic>.from(data);

    final toId = payload['toId']?.toString();
    if (toId == null || toId.isEmpty) return;

    final chatType = int.tryParse(payload['chatType']?.toString() ?? '');
    final chat = await findChatByTargetId(
      toId,
      chatType ?? MessageType.singleMessage.code,
    );
    if (chat == null) return;

    final unread = int.tryParse(payload['unread']?.toString() ?? '') ?? 0;
    if (chat.unread == unread) return;

    chat.unread = unread;
    await db.chatsDao.updateChat(chat);

    final index = chatList.indexWhere((c) => c.chatId == chat.chatId);
    if (index != -1) {
      chatList[index] = chat;
      chatList.refresh();
    }
    Get.log('📖 已读游标同步: chatId=${chat.chatId}, unread=$unread');
  }

  /// 会话列表排序口径：置顶优先、其次消息时间降序。单一来源，供全量排序与定点插入复用。
  int _chatOrder(Chats a, Chats b) {
    if (a.isTop != b.isTop) {
      return b.isTop.compareTo(a.isTop);
    }
    return b.messageTime.compareTo(a.messageTime);
  }

  /// 在**已排序**的 [chatList] 中，[chat] 应插入的下标（第一个「[chat] 应排在其之前」的位置）。
  int _sortedInsertIndex(Chats chat) {
    for (var i = 0; i < chatList.length; i++) {
      if (_chatOrder(chat, chatList[i]) < 0) return i;
    }
    return chatList.length;
  }

  /// 按置顶优先、时间降序排序会话列表（全量：初次加载/批量/新建时用）。
  void sortChatList() {
    _dedupeChatList();
    chatList.sort(_chatOrder);
    chatList.refresh();
  }

  /// 同一会话（ownerId + toId + chatType）在列表里只保留一条。
  ///
  /// DB 层已按 (ownerId,toId) upsert 去重，但内存 [chatList] 在 [_createChat] 里是无条件
  /// `add` 的：并发收到同一好友的多条消息时，首条建会话尚未落库，后续查不到便各自新建，
  /// 于是列表里堆出多条同一好友的会话（末条消息还各不相同）。这里在每次排序前兜底去重，
  /// 冲突时保留更新的一条（sequence 更大，其次 messageTime 更大）。
  void _dedupeChatList() {
    final Map<String, Chats> seen = {};
    for (final chat in chatList) {
      final key = '${chat.ownerId}|${chat.toId}|${chat.chatType}';
      final existing = seen[key];
      if (existing == null) {
        seen[key] = chat;
        continue;
      }
      final keepCurrent = chat.sequence > existing.sequence ||
          (chat.sequence == existing.sequence &&
              chat.messageTime >= existing.messageTime);
      if (keepCurrent) seen[key] = chat;
    }
    if (seen.length != chatList.length) {
      chatList
        ..clear()
        ..addAll(seen.values);
    }
  }

  // ==================== 回调 ====================

  /// 会话切换回调（用于触发消息加载）
  void Function(Chats chat)? onChatChanged;

  /// 消息接收回调（用于添加消息到列表）
  Future<void> Function(IMessage message, Chats chat)? onMessageReceived;
}
