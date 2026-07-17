import 'package:get/get.dart';

import '../../constants/app_constant.dart';
import '../../exceptions/app_exception.dart';
import '../../utils/performance.dart';
import '../../utils/user_scoped_storage.dart';
import '../core/auth/session_user_mixin.dart';
import '../core/base/base_controller.dart';
import '../../constants/app_message.dart';
import '../../utils/sql_like.dart';
import '../database/app_database.dart';
import '../models/chats.dart';
import '../models/friend.dart';
import '../models/message_search_result.dart';
import '../services/message_search_index.dart';

/// 本地搜索（对齐微信）：**联系人 / 私聊 / 群聊记录** 三个分区。
///
/// 两条硬性约束：
/// 1. **全程离线。** 本地搜索不发任何网络请求。此前的实现会在循环里逐个 `getFriendInfo`
///    补对端资料，一次搜索可能串行卡住十几个 HTTP 往返。会话名/头像一律取本地 `chats` 行。
/// 2. **不加载全量命中。** 命中条数由 SQL 的 `COUNT(*)` 得出（见 [MessageSearchIndex.search]），
///    不是把命中消息读进内存再数长度——某个会话命中上万条时那是灾难。
class SearchController extends BaseController with SessionUserMixin {
  static const String _searchHistoryKey = 'search_history';
  static const int _maxHistoryCount = 10;

  /// 总览页每个分区最多展示的条数；超出由「更多」进分类页看全量。
  static const int overviewSectionLimit = 3;

  /// 分类页上限。搜索是给人看的、不是导出——设上限保证任何关键词下内存与渲染都可控。
  static const int categoryLimit = 200;

  final _db = Get.find<AppDatabase>();

  AuthEventSubscription? _authSubscription;

  /// 搜索防抖控制器
  late final DebounceController _searchDebounce;

  /// 搜索轮次号：每次 [_executeSearch] 自增，用于丢弃过期结果（见该方法注释）。
  int _searchGeneration = 0;

  // ==================== 响应式状态 ====================

  /// 三个分区，与微信一致：联系人 / 私聊 / 群聊记录
  final contactResults = <Friend>[].obs;
  final singleChatResults = <MessageSearchResult>[].obs;
  final groupChatResults = <MessageSearchResult>[].obs;

  final searchHistory = <String>[].obs;
  final isSearching = false.obs;
  final RxString currentKeyword = ''.obs;

  // ==================== 生命周期 ====================

  @override
  void onInit() {
    super.onInit();

    // 初始化防抖控制器
    _searchDebounce = DebounceController(
      duration: const Duration(milliseconds: AppConstants.debounceDelayMs),
    );

    // 加载搜索历史
    loadSearchHistory();

    // 搜索历史按用户分桶：SearchController 是常驻单例，切号时必须重载成新用户的历史、
    // 清掉旧用户的内存态与搜索结果，否则会看到上一个账号的搜索历史。
    _authSubscription = bindAuthEvents(
      onSessionReady: (_) {
        clearResults();
        loadSearchHistory();
      },
      onSessionCleared: () {
        searchHistory.clear();
        clearResults();
      },
    );
  }

  @override
  void onClose() {
    _authSubscription?.cancel();
    _searchDebounce.dispose();
    super.onClose();
  }

  // ==================== 搜索历史管理 ====================

  /// 加载搜索历史。
  ///
  /// 总是覆盖内存态（含清空）：切号后若新用户没有历史，也要把旧用户的历史从界面清掉，
  /// 不能因为「新用户历史为空」就保留旧值。
  Future<void> loadSearchHistory() async {
    try {
      final history = UserScopedStorage.read<List>(_searchHistoryKey);
      searchHistory.value =
          history?.map((e) => e.toString()).toList() ?? <String>[];
      Get.log('✅ 已加载 ${searchHistory.length} 条搜索历史');
    } catch (e) {
      Get.log('⚠️ 加载搜索历史失败: $e');
      searchHistory.clear();
    }
  }

  /// 保存搜索到历史记录
  Future<void> saveSearch(String keyword) async {
    final trimmedKeyword = keyword.trim();
    if (trimmedKeyword.isEmpty) return;

    try {
      searchHistory.remove(trimmedKeyword);
      searchHistory.insert(0, trimmedKeyword);
      if (searchHistory.length > _maxHistoryCount) {
        searchHistory.removeRange(_maxHistoryCount, searchHistory.length);
      }
      await UserScopedStorage.write(_searchHistoryKey, searchHistory.toList());
    } catch (e) {
      Get.log('⚠️ 保存搜索历史失败: $e');
    }
  }

  /// 清除搜索历史
  void clearSearchHistory() {
    searchHistory.clear();
    UserScopedStorage.remove(_searchHistoryKey);
    showSuccess('搜索历史已清除');
    Get.log('🗑️ 搜索历史已清除');
  }

  /// 删除单条搜索历史
  void removeSearchHistory(String keyword) {
    searchHistory.remove(keyword);
    UserScopedStorage.write(_searchHistoryKey, searchHistory.toList());
    Get.log('🗑️ 已删除搜索历史: $keyword');
  }

  // ==================== 搜索功能 ====================

  /// 执行搜索（带防抖）
  ///
  /// [keyword] 搜索关键词
  void performSearch(String keyword) {
    _searchDebounce.call(() => _executeSearch(keyword));
  }

  /// 立即执行搜索（不防抖）
  Future<void> searchNow(String keyword) async {
    _searchDebounce.cancel();
    await _executeSearch(keyword);
  }

  /// 执行搜索的核心逻辑。
  ///
  /// 搜索是「最后一次输入说了算」，故每轮领一个自增号，写回结果前校验自己仍是最新的那轮：
  /// 防抖挡不住全部竞态——[searchNow]（回车立即搜）会取消防抖但取消不了**已在途**的那次查询，
  /// 两轮并发时先发起却更慢的那轮会用旧结果覆盖新结果。
  Future<void> _executeSearch(String keyword) async {
    final trimmedKeyword = keyword.trim();
    final generation = ++_searchGeneration;

    if (trimmedKeyword.isEmpty) {
      _clearAllResults();
      return;
    }

    isSearching.value = true;
    currentKeyword.value = trimmedKeyword;
    _clearAllResults();

    if (!ensureLoggedIn(showMessage: false)) {
      isSearching.value = false;
      return;
    }

    final ownerId = currentUserId;

    try {
      // 会话名/头像一次性取本地 chats，避免逐个会话查库（更不该发网络请求）
      final chats = await _db.chatsDao.getAllChats(ownerId) ?? const <Chats>[];
      final chatByTarget = {for (final c in chats) c.toId: c};

      final friends = await _db.friendDao.searchFriends(
        ownerId,
        SqlLike.contains(trimmedKeyword),
        categoryLimit,
      );

      final hits = await Future.wait([
        MessageSearchIndex.search(
          _db.database,
          ownerId: ownerId,
          keyword: trimmedKeyword,
          messageType: MessageType.singleMessage.code,
          limit: categoryLimit,
        ),
        MessageSearchIndex.search(
          _db.database,
          ownerId: ownerId,
          keyword: trimmedKeyword,
          messageType: MessageType.groupMessage.code,
          limit: categoryLimit,
        ),
      ]);

      // 过期轮次直接丢弃：结果与 isSearching 都不能写，否则会覆盖更新一轮的结果
      if (generation != _searchGeneration) return;

      contactResults.value = friends;
      singleChatResults.value = _toResults(
          hits[0], MessageType.singleMessage.code, chatByTarget);
      groupChatResults.value = _toResults(
          hits[1], MessageType.groupMessage.code, chatByTarget);

      // 有结果才记历史。不限关键词长度——中文单字搜索很常见（"你"、"图"），
      // 此前的 length > 1 会让它们永远进不了历史。
      if (hasResults) {
        saveSearch(trimmedKeyword);
      }
    } catch (e) {
      if (generation != _searchGeneration) return;
      showError(AppException('搜索失败', details: e));
    } finally {
      // 只有仍是最新一轮才熄灯：过期轮次提前把 isSearching 置 false，
      // 会让在途的新一轮显示成「已搜完但没结果」。
      if (generation == _searchGeneration) {
        isSearching.value = false;
      }
    }
  }

  /// 把索引层的会话命中补上展示信息（名称/头像）。
  ///
  /// 名称优先级：会话行 > 裸 id 兜底。全部来自本地，不查网络——会话行本就是为「会话列表」
  /// 准备的展示信息，和微信搜索结果里显示的是同一个名字。
  ///
  /// 这里**不拿好友表兜底**：能传进来的好友只有「命中了关键词的那些」，用它兜底等于
  /// 「对端名字恰好也含关键词时才有名字」，是个看起来在工作、实则随关键词飘的兜底。
  /// 真正的兜底是会话行；连会话行都没有（罕见）就显示 id，至少是稳定可预期的。
  List<MessageSearchResult> _toResults(
    List<ConversationHit> hits,
    int chatType,
    Map<String, Chats> chatByTarget,
  ) {
    return hits.map((hit) {
      final chat = chatByTarget[hit.conversationId];
      final name = chat?.name;
      return MessageSearchResult(
        conversationId: hit.conversationId,
        chatType: chatType,
        name: (name != null && name.isNotEmpty) ? name : hit.conversationId,
        avatar: chat?.avatar,
        matchCount: hit.matchCount,
        previewText: hit.latest.previewText,
        messageTime: hit.latest.messageTime,
      );
    }).toList();
  }

  void _clearAllResults() {
    contactResults.clear();
    singleChatResults.clear();
    groupChatResults.clear();
  }

  /// 是否有搜索结果
  bool get hasResults =>
      contactResults.isNotEmpty ||
      singleChatResults.isNotEmpty ||
      groupChatResults.isNotEmpty;

  /// 清空搜索结果
  /// 清空搜索态。切号（[bindAuthEvents]）与退出搜索都会调。
  ///
  /// 必须**推进轮次号**：`_searchDebounce.cancel()` 只挡得住「还没发起」的那次，挡不住
  /// **已在途**的查询——它捕获的是旧账号的 ownerId，会在清空之后把上一个账号的结果写回界面。
  /// 推进轮次让在途的那轮在写回时判定自己过期、直接丢弃。
  void clearResults() {
    _searchGeneration++;
    _clearAllResults();
    currentKeyword.value = '';
    isSearching.value = false;
    _searchDebounce.cancel();
  }
}
