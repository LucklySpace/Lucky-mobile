import 'package:flutter/material.dart';
import 'package:flutter_im/app/models/user.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_message.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../../utils/date.dart';
import '../../../controller/chat/chat_group_controller.dart';
import '../../../controller/chat_controller.dart';
import '../../../controller/user_controller.dart';
import '../../../models/chats.dart';
import '../../../models/group_member.dart';
import '../../../models/message_receive.dart';
import '../../../services/message_normalizer.dart';
import '../../widgets/bubble/audio_bubble.dart';
import '../../widgets/bubble/call_record_bubble.dart';
import '../../widgets/bubble/file_bubble.dart';
import '../../widgets/bubble/forward_bubble.dart';
import '../../widgets/bubble/group_invite_bubble.dart';
import '../../widgets/bubble/image_bubble.dart';
import '../../widgets/bubble/location_bubble.dart';
import '../../widgets/bubble/sticker_bubble.dart';
import '../../widgets/bubble/system_bubble.dart';
import '../../widgets/dialog/app_dialog.dart';
import '../../widgets/icon/icon_font.dart';
import '../../widgets/bubble/text_bubble.dart';
import '../../widgets/bubble/video_bubble.dart';
import '../../widgets/chat/forward_target_sheet.dart';
import '../../widgets/common/offline_banner.dart';
import 'message_input.dart';

/// 消息页面，展示聊天消息列表和输入框
/// 特性：
/// - 显示会话名称、头像及消息气泡（文本、图片、视频、系统消息）。
/// - 支持滑动加载更多消息，自动滚动到最新消息。
/// - 上下消息时间差小于 5 分钟不显示时间标签，时间标签统一在列表中展示。
/// - 提供返回按钮和聊天信息跳转功能。
class MessagePage extends StatefulWidget {
  const MessagePage({super.key});

  @override
  State<MessagePage> createState() => _MessagePageState();
}

/// 必须是 StatefulWidget：页面持有 TextEditingController 与 ScrollController，
/// 而 StatelessWidget 上的 `dispose()` 框架根本不会调用——此前这两个 controller 一直在泄漏。
/// 草稿回填也从构造函数移到 initState（构造函数里读 Rx、做副作用不安全，widget 可能被反复重建）。
class _MessagePageState extends State<MessagePage> {
  // 常量定义
  static const _appBarTitleStyle = TextStyle(
    fontSize: AppSizes.font16,
    fontWeight: FontWeight.w600,
  );
  static const _loadingPadding = EdgeInsets.all(AppSizes.spacing10);
  static const _noMoreMessagesPadding =
      EdgeInsets.symmetric(vertical: AppSizes.spacing16);
  static String get _defaultName => 'common.unknown_user'.tr; // 默认用户名
  static const _defaultAvatar = ''; // 默认头像 URL
  static const _timeFormat = 'yy/MM/dd'; // 时间格式
  static const _timePadding =
      EdgeInsets.symmetric(vertical: AppSizes.spacing8); // 时间标签边距

  // 主题相关的样式不能做成 static final：类初始化时 Get.context 还是 null，
  // 会被永久固定成浅色，切换主题不再生效。改为每次 build 现取。
  TextStyle get _hintStyle =>
      TextStyle(fontSize: AppSizes.font12, color: AppColors.themed.textHint);

  ChatController get controller => Get.find<ChatController>();

  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final draft = controller.currentChat.value?.draft;
    if (draft != null && draft.isNotEmpty) {
      _textController.text = draft;
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 不能 `as User` 硬转：userInfo 在冷启动 / getUserInfo 未返回时是 null，
    // 直接转会抛 type cast 异常把整个会话页打崩。空态用一个占位对象兜住即可
    // （只用于取昵称头像，缺就退回默认值）。
    final userInfo = Get.find<UserController>().userInfo.value ??
        User(
          userId: '',
          name: _defaultName,
          avatar: _defaultAvatar,
          gender: 0,
        );

    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Obx(() => controller.selectionMode.value
            ? _buildSelectionAppBar()
            : _buildAppBar(userInfo)),
      ),
      resizeToAvoidBottomInset: true, // 确保键盘弹出时正确调整布局
      body: Column(
        children: [
          /// 离线提示：用户在会话里发消息时最需要知道现在没网
          const OfflineBanner(),

          /// 消息列表
          /// 顶部不需要 SafeArea，因为 AppBar 已经处理了状态栏
          Expanded(child: _buildMessageList(userInfo)),

          /// 多选模式显示批量操作栏，否则显示输入框
          /// 底部安全区由 MessageInput 内部处理（用输入区背景色铺满，避免与底部脱离）
          Obx(() => controller.selectionMode.value
              ? _buildSelectionActionBar()
              : MessageInput(
                  textController: _textController,
                  controller: controller,
                )),
        ],
      ),
    );
  }

  /// 多选模式顶栏：取消 + 已选计数
  PreferredSizeWidget _buildSelectionAppBar() {
    return AppBar(
      elevation: 0,
      centerTitle: true,
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: controller.exitSelectionMode,
      ),
      title: Obx(() => Text(
            controller.selectedMessages.isEmpty
                ? 'chat.select_messages'.tr
                : 'chat.selected_count'.trParams(
                    {'count': '${controller.selectedMessages.length}'}),
            style: _appBarTitleStyle,
          )),
    );
  }

  /// 多选模式底部操作栏：转发 / 删除
  Widget _buildSelectionActionBar() {
    return SafeArea(
      top: false,
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          color: AppColors.themed.cardSurface,
          border: Border(top: BorderSide(color: AppColors.themed.divider)),
        ),
        child: Obx(() {
          final hasSelection = controller.selectedMessages.isNotEmpty;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _selectionAction(
                icon: Icons.forward,
                label: 'chat.forward'.tr,
                enabled: hasSelection,
                onTap: _onForwardSelected,
              ),
              _selectionAction(
                icon: Icons.delete_outline,
                label: 'chat.delete'.tr,
                enabled: hasSelection,
                onTap: _onDeleteSelected,
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _selectionAction({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final color =
        enabled ? AppColors.themed.textPrimary : AppColors.themed.textHint;
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 12, color: color)),
          ],
        ),
      ),
    );
  }

  Future<void> _onForwardSelected() async {
    final targets = await ForwardTargetSheet.show(context);
    if (targets == null || targets.isEmpty) return;

    // 多条时让用户选逐条 / 合并；单条直接逐条转发
    bool merge = false;
    if (controller.selectedMessages.length > 1) {
      final choice = await _askForwardMode();
      if (choice == null) return; // 取消
      merge = choice;
    }

    if (merge) {
      await controller.forwardSelectedMergedMessages(targets);
    } else {
      await controller.forwardSelectedMessages(targets);
    }
    Get.snackbar('info'.tr, 'chat.forwarded'.tr);
  }

  /// 逐条 / 合并 选择。返回 true=合并，false=逐条，null=取消。
  Future<bool?> _askForwardMode() {
    return Get.dialog<bool>(
      SimpleDialog(
        title: Text('chat.forward'.tr),
        children: [
          SimpleDialogOption(
            onPressed: () => Get.back(result: false),
            child: Text('chat.forward_each'.tr),
          ),
          SimpleDialogOption(
            onPressed: () => Get.back(result: true),
            child: Text('chat.forward_merge'.tr),
          ),
        ],
      ),
    );
  }

  Future<void> _onDeleteSelected() async {
    final count = controller.selectedMessages.length;
    final confirmed = await AppDialog.danger(
      title: 'chat.delete_message'.tr,
      content: 'chat.delete_selected_confirm'.trParams({'count': '$count'}),
      confirmText: 'chat.delete'.tr,
    );
    if (confirmed) {
      await controller.deleteSelectedMessages();
    }
  }

  // --- UI 构建方法 ---

  /// 构建 AppBar
  PreferredSizeWidget _buildAppBar(User userInfo) {
    return AppBar(
      elevation: 0,
      centerTitle: true,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new),
        onPressed: () => Get.toNamed(Routes.HOME),
      ),
      title: Obx(() {
        final chat = controller.currentChat.value;
        final typing =
            chat != null && (controller.typingBySession[chat.chatId] ?? false);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(chat?.name ?? _defaultName, style: _appBarTitleStyle),
            if (typing)
              Text(
                'chat.typing'.tr,
                style: const TextStyle(fontSize: 12, color: Color(0xFF07C160)),
              ),
          ],
        );
      }),
      actions: [
        IconButton(
          // 详情入口统一用横向三点（与 lucky-client 的 icon-sandian、好友资料页一致）
          icon: Icon(Iconfont.fromName('sandian'),
              color: AppColors.themed.textPrimary),
          onPressed: () {
            final chat = controller.currentChat.value;
            if (chat == null) return;

            final isGroup = chat.chatType == MessageType.groupMessage.code;
            if (isGroup) {
              Get.toNamed(
                '${Routes.HOME}${Routes.GROUP_CHAT_INFO}',
                arguments: {'chat': chat},
              )?.then((_) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  controller.group.refreshMessageMemberUiIfNeeded();
                });
              });
            } else {
              Get.toNamed(
                '${Routes.HOME}${Routes.CHAT_INFO}',
                arguments: {
                  'avatar': chat.fullAvatar,
                  'name': chat.name.isNotEmpty ? chat.name : _defaultName,
                  'friendId': chat.toId,
                  'chat': chat,
                },
              );
            }
          },
        ),
      ],
    );
  }

  /// 构建消息列表
  Widget _buildMessageList(User userInfo) {
    return Obx(() {
      final messages = controller.message.messageList;
      // 关键：在 Obx 同步作用域内读一次 length，收集对 messageList 的依赖。
      // 否则 .length/[index] 只在下面 GetBuilder 的闭包里被读到（已脱离 Obx 追踪区），
      // 新增/替换消息不会触发本 Obx 重建 → 表现为「发任何消息都不进列表，退出重进才有」。
      // GetX 的 RxList 一旦被读过，任意增删改都会通知订阅者。
      final messageCount = messages.length;
      final isLoadingMore = controller.isLoadingMore.value;
      final hasMoreMessages = controller.hasMoreMessages.value;

      // 会话与当前用户在整个列表内是同一个值——在这里读一次，不要放进 itemBuilder：
      // 放进去的话每条消息都会重复解析一遍，且会把 Rx 订阅散进每个 item。
      final chat = controller.currentChat.value;
      final myId = controller.userId.value;

      // 群成员用 GetBuilder 手动刷新，不订阅 RxMap，避免群设置页改昵称时后台 Obx 崩溃
      return GetBuilder<ChatGroupController>(
        tag: 'chat_group',
        id: ChatGroupController.groupMembersUiId,
        builder: (_) => NotificationListener<ScrollNotification>(
          onNotification: (scrollInfo) {
            if (scrollInfo.metrics.pixels ==
                    scrollInfo.metrics.maxScrollExtent &&
                !controller.isLoadingMore.value &&
                controller.hasMoreMessages.value &&
                chat != null) {
              controller.handleSetMessageList(chat, loadMore: true);
            }
            return true;
          },
          child: ListView.builder(
            controller: _scrollController,
            reverse: true,
            // 预渲染视口外一屏，快速滑动时不容易出现空白
            cacheExtent: 600,
            itemCount: messageCount + 1,
            itemBuilder: (context, index) {
              if (index == messageCount) {
                return _buildListFooter(
                  isLoadingMore: isLoadingMore,
                  hasMoreMessages: hasMoreMessages,
                  messageCount: messageCount,
                );
              }
              return _buildMessageItem(
                index: index,
                message: messages[index],
                chat: chat,
                myId: myId,
                userInfo: userInfo,
              );
            },
          ),
        ),
      );
    });
  }

  /// 构建列表底部（加载状态或无更多消息提示）
  Widget _buildListFooter({
    required bool isLoadingMore,
    required bool hasMoreMessages,
    required int messageCount,
  }) {
    if (isLoadingMore) {
      return const Center(
        child: Padding(
          padding: _loadingPadding,
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (!hasMoreMessages && messageCount >= controller.pageSize) {
      return Center(
        child: Padding(
          padding: _noMoreMessagesPadding,
          child: Text('chat.no_more'.tr, style: _hintStyle),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  /// 解析这条消息该展示的昵称与头像。
  ///
  /// - 自己发的：一律用自己的资料
  /// - 单聊对端：用会话上的名称/头像
  /// - 群聊对端：查群成员，按 GroupMember.displayName 口径显示
  ///   （好友备注 > 群昵称 > 用户昵称），查不到时兜底
  GroupSenderDisplay _resolveSender(
    IMessage message,
    Chats? chat,
    User userInfo,
    bool isMe,
  ) {
    if (isMe) {
      return GroupSenderDisplay(
        name: userInfo.name.isNotEmpty ? userInfo.name : _defaultName,
        avatarUrl: userInfo.avatar,
      );
    }

    if (chat == null) return GroupSenderDisplay.unknown;

    if (chat.chatType == MessageType.groupMessage.code) {
      return controller.resolveGroupMessageSender(
        groupId: chat.toId,
        senderId: message.fromId,
      );
    }

    // 单聊不显示发送者名称：对端是谁在标题栏已知，气泡上方再挂一遍名字是冗余（主流 IM 只在群聊显示
    // 发送人名）。返回空名 → BubbleFrame 的 name.isNotEmpty 判断自然隐藏该行；头像仍保留。
    return GroupSenderDisplay(
      name: '',
      avatarUrl: chat.avatar,
    );
  }

  /// 构建消息项（包括时间标签和气泡）
  Widget _buildMessageItem({
    required int index,
    required IMessage message,
    required Chats? chat,
    required String myId,
    required User userInfo,
  }) {
    // 严谨判断是否为“我”发送
    final isMe = MessageNormalizer.isFromUser(message, myId);
    final sender = _resolveSender(message, chat, userInfo, isMe);

    // 计算是否显示时间（与上一条消息时间差小于 5 分钟不显示）
    final showTime = _shouldShowTime(index, message);

    // 构建消息气泡：内容类型没有注册对应气泡时兜底走文本气泡
    final contentType = MessageContentType.fromCode(message.messageContentType);
    final bubbleBuilder = contentType.isGroupOperationType
        ? _buildSystemBubble
        : (_messageBubbleMap[contentType] ?? _buildTextBubble);
    final bubble = bubbleBuilder(
      message: message,
      isMe: isMe,
      name: sender.name,
      avatar: sender.avatarUrl,
    );

    // RepaintBoundary：把每条消息隔离成独立图层。滚动时只有进出视口的条目需要重绘，
    // 否则任意一条气泡的重绘（如语音播放动画、图片加载完成）会连带整个列表所在图层一起重画。
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTime)
          Padding(
            padding: _timePadding,
            child: Text(
              DateUtil.getTimeToDisplay(message.messageTime, _timeFormat, true),
              style: _hintStyle,
              textAlign: TextAlign.center,
            ),
          ),
        bubble,
      ],
    );

    return RepaintBoundary(
      // key 按 messageId 绑定：列表是 reverse 的，新消息插在 index 0，
      // 没有 key 时 Flutter 按「位置」复用 Element —— 有状态的气泡（如 AudioBubble 的播放状态）
      // 会错位挂到别的消息上，正在播放的语音会跳到新来的那条。
      key: ValueKey(message.messageId.isNotEmpty
          ? message.messageId
          : message.messageTempId ?? index),
      // 多选模式：整行前置复选框，点击整行切换选中；抑制气泡自身手势（长按菜单等）
      child: Obx(() {
        if (!controller.selectionMode.value) return content;
        final selected = controller.isSelected(message);
        return InkWell(
          onTap: () => controller.toggleSelect(message),
          child: Container(
            color: selected
                ? AppColors.primary.withValues(alpha: 0.08)
                : Colors.transparent,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(
                    selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: selected
                        ? AppColors.primary
                        : AppColors.themed.textHint,
                    size: 22,
                  ),
                ),
                Expanded(child: IgnorePointer(child: content)),
              ],
            ),
          ),
        );
      }),
    );
  }

  // --- 辅助方法 ---

  /// 判断是否显示时间（与上一条消息时间差小于 5 分钟不显示）
  bool _shouldShowTime(int index, IMessage message) {
    if (index == controller.messageList.length - 1) {
      return true; // 最后一条消息（时间线上最早）始终显示时间
    }
    final prevMessage = controller.messageList[index + 1];
    return DateUtil.shouldDisplayTime(
        message.messageTime, prevMessage.messageTime);
  }

  /// 消息气泡映射表。
  ///
  /// 未注册的内容类型会 fallback 成文本气泡——而文本气泡读的是 TextMessageBody.text，
  /// 对非文本消息体必然是 null，表现为「收到一条空白消息」。所以后端有的内容类型这里必须都有。
  static const _messageBubbleMap = {
    MessageContentType.file: _buildFileBubble,
    MessageContentType.image: _buildImageBubble,
    MessageContentType.video: _buildVideoBubble,
    MessageContentType.audio: _buildAudioBubble,
    MessageContentType.sticker: _buildStickerBubble,
    MessageContentType.callRecord: _buildCallRecordBubble,
    MessageContentType.inviteToGroup: _buildGroupInviteBubble,
    MessageContentType.text: _buildTextBubble,
    MessageContentType.forward: _buildForwardBubble,
    MessageContentType.location: _buildLocationBubble,
    MessageContentType.locationShare: _buildSystemBubble, // 实时共享信令:会话内提示行
    MessageContentType.recallMessage: _buildSystemBubble,
    MessageContentType.tip: _buildSystemBubble,
  };

  /// 位置气泡
  static Widget _buildLocationBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      LocationBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 语音气泡
  static Widget _buildAudioBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      AudioBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 表情包气泡
  static Widget _buildStickerBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      StickerBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 通话记录气泡
  static Widget _buildCallRecordBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      CallRecordBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 群邀请气泡
  static Widget _buildGroupInviteBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      GroupInviteBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 构建图片气泡
  static Widget _buildImageBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      ImageBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 构建视频气泡
  static Widget _buildVideoBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      VideoBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 构建文本气泡
  static Widget _buildTextBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      MessageBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 构建文件气泡
  static Widget _buildFileBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      FileBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 构建合并转发「聊天记录」卡片气泡
  static Widget _buildForwardBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      ForwardBubble(
        message: message,
        isMe: isMe,
        name: name,
        avatar: avatar,
      );

  /// 构建系统消息气泡
  static Widget _buildSystemBubble({
    required IMessage message,
    required bool isMe,
    required String name,
    required String avatar,
  }) =>
      SystemMessageBubble(message: message);
}
