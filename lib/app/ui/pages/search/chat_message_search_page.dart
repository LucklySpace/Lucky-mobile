import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_message.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../utils/date.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/search_controller.dart' as search_ctrl;
import '../../../database/app_database.dart';
import '../../../models/chats.dart';
import '../../../models/message_search_result.dart';
import '../../../services/message_search_index.dart';
import '../../widgets/text/highlighted_text.dart';

/// 会话内消息搜索结果页：某个会话里所有命中关键词的消息，点一条进聊天。
///
/// 命中消息**进这个页面时才按会话查**，不由上一页预加载：总览页对每个会话只拿
/// 「命中条数 + 最新一条」（见 [MessageSearchIndex.search]），某会话命中上万条时
/// 预加载全部只为了显示一个数字是灾难。
class ChatMessageSearchPage extends StatefulWidget {
  const ChatMessageSearchPage({super.key});

  @override
  State<ChatMessageSearchPage> createState() => _ChatMessageSearchPageState();
}

class _ChatMessageSearchPageState extends State<ChatMessageSearchPage> {
  late final MessageSearchResult? _result;
  late final String _keyword;
  late final Future<List<MessageHit>> _hits;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    _result = args['result'] as MessageSearchResult?;
    _keyword = args['keyword']?.toString() ?? '';
    _hits = _load();
  }

  Future<List<MessageHit>> _load() async {
    final result = _result;
    if (result == null || _keyword.isEmpty) return const [];
    return MessageSearchIndex.searchInConversation(
      Get.find<AppDatabase>().database,
      ownerId: Get.find<search_ctrl.SearchController>().currentUserId,
      keyword: _keyword,
      conversationId: result.conversationId,
      messageType: result.chatType,
      // 与分类页同一上限：搜索是给人看的，不是导出
      limit: search_ctrl.SearchController.categoryLimit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result == null) {
      return Scaffold(body: Center(child: Text('search.no_result'.tr)));
    }

    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text(result.name),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
      ),
      body: FutureBuilder<List<MessageHit>>(
        future: _hits,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final hits = snapshot.data ?? const <MessageHit>[];
          if (hits.isEmpty) {
            return Center(
              child: Text('search.empty'.tr,
                  style: TextStyle(color: AppColors.themed.textHint)),
            );
          }
          return ListView.separated(
            itemCount: hits.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              indent: AppSizes.spacing16,
              color: AppColors.themed.divider,
            ),
            itemBuilder: (context, index) => _HitRow(
              hit: hits[index],
              keyword: _keyword,
              onTap: () => _openChat(result),
            ),
          );
        },
      ),
    );
  }

  /// 打开该会话。
  ///
  /// 定位到具体那条消息需要按 sequence 反查它在第几页并滚过去——当前消息列表是
  /// 「按页往回读 + 内存窗口化」的模型，没有稳定的锚点滚动能力，强行做会在
  /// 分页边界上跳错位置。这里先只做「打开会话」，把消息定位留到有锚点能力之后。
  Future<void> _openChat(MessageSearchResult result) async {
    final chatCtrl = Get.find<ChatController>();
    final existing = chatCtrl.chatList.firstWhereOrNull(
      (Chats c) =>
          c.toId == result.conversationId && c.chatType == result.chatType,
    );
    if (existing != null) {
      await chatCtrl.changeCurrentChat(existing);
      return;
    }

    if (result.chatType == MessageType.groupMessage.code) {
      await chatCtrl.openGroupChat(
        result.conversationId,
        name: result.name,
        avatar: result.avatar,
      );
    }
  }
}

/// 单条命中消息：高亮关键词 + 时间。
class _HitRow extends StatelessWidget {
  const _HitRow({
    required this.hit,
    required this.keyword,
    required this.onTap,
  });

  final MessageHit hit;
  final String keyword;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;
    return ListTile(
      onTap: onTap,
      // 高亮复用 HighlightedText：它与搜索同口径（按 token 相邻匹配），
      // 不会出现「搜得到却高亮不出来」——正文里的标点在两侧都被当分隔符跳过。
      title: HighlightedText(
        text: hit.previewText,
        keyword: keyword,
        maxLines: 2,
        style: TextStyle(fontSize: AppSizes.font15, color: colors.textPrimary),
      ),
      trailing: Text(
        DateUtil.getTimeToDisplay(hit.messageTime, 'yy/MM/dd', true),
        style: TextStyle(fontSize: AppSizes.font12, color: colors.textHint),
      ),
    );
  }
}
