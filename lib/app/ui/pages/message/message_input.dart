import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_message.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/chat_controller.dart';
import '../map/location_picker_page.dart';
import '../map/location_share_page.dart';
import '../../../controller/user_controller.dart';
import '../../../services/client_config_store.dart';
import '../../../models/group_member.dart';
import '../../widgets/chat/voice_recorder_button.dart';
import '../../widgets/emoji/sticker_panel.dart';

class MessageInput extends StatefulWidget {
  final TextEditingController textController; // 外部传入的文本控制器
  final ChatController controller; // 聊天控制器

  const MessageInput({
    super.key,
    required this.textController,
    required this.controller,
  });

  @override
  State<MessageInput> createState() => _MessageInputState();
}

class _MessageInputState extends State<MessageInput> {
  // --- 常量 ---
  static const _minInputHeight = 40.0; // 输入胶囊 / 发送键最小高度
  static const _inputRadius = AppSizes.radius8; // 输入框圆角（小圆角矩形）
  /// 面板高度：表情与附件面板共用，切换时不跳高。
  /// 与 [StickerPanel.panelHeight] 一致（320，比旧版 250 高一截，一屏多露一行表情）。
  static const _emojiPickerHeight = StickerPanel.panelHeight;
  static const _iconSize = 26.0; // 工具图标尺寸
  static const _iconButtonSize = 40.0; // 圆形图标按钮点击区
  static const _mentionTrigger = '@';
  static const _animationDuration = Duration(milliseconds: 180);

  // --- 状态 ---
  bool _showEmojiPicker = false;
  bool _showAttachmentPanel = false; // 微信式「+」宫格面板
  bool _voiceMode = false; // true = 「按住说话」，false = 文本输入
  bool _hasText = false;
  bool _isReadOnly = false; // 当为 true 时：输入框可聚焦但不会唤起系统键盘

  // --- 控制器 / 焦点 ---
  late final TextEditingController _richTextController;
  final FocusNode _focusNode = FocusNode();
  TextSelection? _lastSelection; // 记录切换时的光标位置，便于恢复
  final PageController _attachPageController = PageController();
  late final Worker _reeditWorker;
  int _attachPage = 0; // 附件面板当前页

  @override
  void initState() {
    super.initState();

    // 使用外部传入的 controller（不在这里 dispose）
    _richTextController = widget.textController;
    _richTextController.addListener(_onTextChanged);
    _richTextController.addListener(_checkForMentionTrigger);
    _reeditWorker =
        ever<String?>(widget.controller.message.reeditDraft, (text) {
      if (text == null || text.isEmpty || !mounted) return;
      _richTextController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      widget.controller.message.reeditDraft.value = null;
      _focusNode.requestFocus();
    });

    // 处理键盘 Backspace（删除 @username 的整段）
    _focusNode.onKeyEvent = _handleKeyEvent;

    // 焦点监听：如果焦点获得而表情面板处于打开状态（我们想要隐藏系统键盘），则确保键盘隐藏
    _focusNode.addListener(() {
      if (_focusNode.hasFocus && _showEmojiPicker) {
        // 保持输入框聚焦，但隐藏系统键盘
        SystemChannels.textInput.invokeMethod('TextInput.hide');
      }
    });
  }

  @override
  void dispose() {
    _richTextController.removeListener(_onTextChanged);
    _richTextController.removeListener(_checkForMentionTrigger);
    _reeditWorker.dispose();
    _focusNode.dispose();
    _attachPageController.dispose();
    super.dispose();
  }

  // --- 文本监听 ---
  void _onTextChanged() {
    final text = _richTextController.text;
    final hasText = text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }

    // 更新草稿
    final chatId = widget.controller.currentChat.value?.chatId;
    if (chatId != null) {
      // 如果文本为空，则清除草稿；否则保存草稿
      final draft = text.isNotEmpty ? text : null;
      widget.controller.session.updateDraft(chatId, draft);
    }

    // 正在输入：通知对端（内部节流，仅单聊生效）
    if (hasText) {
      widget.controller.notifyTyping();
    }
  }

  // --- mention 触发检测 ---
  void _checkForMentionTrigger() {
    final text = _richTextController.text;
    final selection = _richTextController.selection;

    // 只有在光标位于末尾并刚刚输入 '@' 且前面为空格或开头，且当前会话是群聊时触发
    if (selection.baseOffset > 0 &&
        selection.baseOffset == text.length &&
        text.endsWith(_mentionTrigger) &&
        (text.length == 1 || text[text.length - 2] == ' ')) {
      if (widget.controller.currentChat.value?.chatType ==
          MessageType.groupMessage.code) {
        _showMentionDrawer();
      }
    }
  }

  /// 本条消息里被 @ 的成员：展示名 → userId。
  ///
  /// 光有文本里的「@张三」是不够的——后端要的是 `mentionedUserIds`（userId 列表），
  /// 而且昵称可能重名、可能被改，只能在插入的当下把 userId 记下来。
  final Map<String, String> _mentions = {};

  /// 本条消息是否 @ 全体
  bool _mentionAll = false;

  /// 收集当前输入框文本里**仍然存在**的提及。
  ///
  /// 用户可能把「@张三」删掉了但 _mentions 里还留着记录——发送前按文本回扫一遍，
  /// 否则会 @ 到一个文本里根本没提到的人。
  List<String> _resolveMentionedUserIds() {
    final text = _richTextController.text;
    return _mentions.entries
        .where((e) => text.contains('@${e.key}'))
        .map((e) => e.value)
        .toList();
  }

  void _clearMentions() {
    _mentions.clear();
    _mentionAll = false;
  }

  void _insertMention(String displayName, String userId) {
    final text = _richTextController.text;
    final selection = _richTextController.selection;

    if (displayName.isEmpty) return;

    if (text.contains('@$displayName')) {
      Get.snackbar(
        'info'.tr,
        'chat.already_mentioned'.tr,
        snackPosition: SnackPosition.TOP,
        duration: const Duration(seconds: 2),
      );
      Navigator.pop(context);
      return;
    }

    if (userId == _mentionAllId) {
      _mentionAll = true;
    } else {
      _mentions[displayName] = userId;
    }

    // 把刚输入的那个 '@' 替换成 '@昵称 '，光标落到昵称之后
    final cursor = selection.baseOffset.clamp(0, text.length);
    final head = cursor > 0 ? text.substring(0, cursor - 1) : '';
    final newText = '$head@$displayName ${text.substring(cursor)}';
    final newCursor = head.length + displayName.length + 2;

    _richTextController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCursor),
    );
    Navigator.pop(context);
  }

  /// @全体 的哨兵 ID（不是真实 userId，只用于本地区分）
  static const String _mentionAllId = '__all__';

  /// 把插入下标夹到 [0, len]，且不落在 UTF-16 代理对中间（落在中间则前移一位到边界），
  /// 避免 substring 切出孤立代理字符导致 emoji 变「?口」。
  int _safeInsertOffset(String text, int offset) {
    var o = offset.clamp(0, text.length);
    if (o > 0 && o < text.length) {
      final prev = text.codeUnitAt(o - 1);
      final cur = text.codeUnitAt(o);
      final midSurrogate =
          prev >= 0xD800 && prev <= 0xDBFF && cur >= 0xDC00 && cur <= 0xDFFF;
      if (midSurrogate) o -= 1;
    }
    return o;
  }

  // --- emoji 插入与删除 ---
  void _insertEmoji(String emoji) {
    String text = _richTextController.text;
    TextSelection sel = _richTextController.selection;

    // 如果当前 selection 无效，使用保留的 lastSelection 或追加到末尾
    if (!sel.isValid) {
      sel = _lastSelection ?? TextSelection.collapsed(offset: text.length);
    }

    // 插入下标必须落在合法边界：若落在某个已有 emoji 的 UTF-16 代理对中间，
    // substring 会把它切成孤立代理（无字形的非法字符）→ 显示成「?口」。这里前移到边界规避。
    final start = _safeInsertOffset(text, sel.baseOffset);
    final newText = text.substring(0, start) + emoji + text.substring(start);
    final newCursorPosition = start + emoji.length;

    _richTextController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCursorPosition),
    );

    // 确保表情面板仍然显示，且系统键盘保持隐藏
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      // 将焦点保持在输入框，这样会看到光标（但是 keyboard 被隐藏）
      FocusScope.of(context).requestFocus(_focusNode);
      _lastSelection = _richTextController.selection;
    });
  }

  // Emoji 面板上的删除按钮（利用 characters 更稳健地删除 emoji/grapheme）
  void _deleteLastGrapheme() {
    final text = _richTextController.text;
    if (text.isEmpty) return;

    // 使用 characters 包的 API 更稳妥（如果项目未引入 characters，请继续使用字符串操作）
    try {
      final chars = text.characters;
      final shortened = chars.take(chars.length - 1).toString();
      _richTextController.text = shortened;
      _richTextController.selection =
          TextSelection.collapsed(offset: _richTextController.text.length);
    } catch (_) {
      // 回退到最简单的做法
      _richTextController.text =
          text.substring(0, text.length - 1).substring(0, text.length - 1);
      _richTextController.selection =
          TextSelection.collapsed(offset: _richTextController.text.length);
    }
  }

  // --- 退格特殊处理（按键事件） ---
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace) {
      return _handleBackspace()
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  bool _handleBackspace() {
    final text = _richTextController.text;
    final selection = _richTextController.selection;

    if (!selection.isValid ||
        !selection.isCollapsed ||
        selection.baseOffset <= 0) {
      return false;
    }

    final textBeforeCursor = text.substring(0, selection.baseOffset);
    // 匹配以空格或行首开头，最后是 @xxx 并可能以空格结尾
    final match = RegExp(r'(^|\s)@\S+\s*$').firstMatch(textBeforeCursor);

    if (match != null) {
      final newText = text.replaceRange(match.start, selection.baseOffset, '');
      _richTextController.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: match.start),
      );
      return true;
    }
    return false;
  }

  // --- 表情面板切换逻辑（关键改动） ---
  /// 切换表情面板显示：
  /// - 打开面板：设置 readOnly=true、记录 selection、给输入框请求焦点（显示光标）但隐藏系统键盘
  /// - 关闭面板：设置 readOnly=false、恢复 selection、请求焦点并唤起系统键盘
  void _toggleEmojiPicker() {
    if (!_showEmojiPicker) {
      // 打开表情面板：记录当前 selection 并将输入框设为 readOnly（这样 requestFocus 不会弹出键盘）
      _lastSelection = _richTextController.selection;
      setState(() {
        _showEmojiPicker = true;
        _showAttachmentPanel = false; // 两个面板互斥
        _isReadOnly = true;
      });

      // 请求焦点以显示光标，但同时隐藏系统键盘以保证不会弹起
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusScope.of(context).requestFocus(_focusNode);
        SystemChannels.textInput.invokeMethod('TextInput.hide');
      });
    } else {
      // 关闭表情面板：允许输入（readOnly=false），恢复 selection 并唤起键盘
      setState(() {
        _showEmojiPicker = false;
        _isReadOnly = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusScope.of(context).requestFocus(_focusNode);
        // 恢复 selection（如果存在）
        _richTextController.selection = _lastSelection ??
            TextSelection.collapsed(offset: _richTextController.text.length);
        SystemChannels.textInput.invokeMethod('TextInput.show');
      });
    }
  }

  /// 点击输入框的行为：
  /// - 如果当前表情面板打开，按你的实际需求我们把它关闭并唤起键盘（这是常见 UX）
  /// - 否则正常获取焦点并唤起键盘
  void _onInputTap() {
    if (_showEmojiPicker || _showAttachmentPanel) {
      setState(() {
        _showEmojiPicker = false;
        _showAttachmentPanel = false;
        _isReadOnly = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusScope.of(context).requestFocus(_focusNode);
        _richTextController.selection = _lastSelection ??
            TextSelection.collapsed(offset: _richTextController.text.length);
        SystemChannels.textInput.invokeMethod('TextInput.show');
      });
    } else {
      FocusScope.of(context).requestFocus(_focusNode);
      SystemChannels.textInput.invokeMethod('TextInput.show');
    }
  }

  // --- mention 列表底部弹窗 ---
  /// 展示**真实群成员**供选择。
  ///
  /// 原本这里是 `itemCount: 20` + `'用户 $index'` 的假列表——选出来的根本不是群里的人，
  /// 更没有 userId 可传给后端。
  Future<void> _showMentionDrawer() async {
    final chat = widget.controller.currentChat.value;
    if (chat == null) return;

    final members = await widget.controller.getGroupMembers(chat.toId);
    if (!mounted) return;

    final myId = Get.find<UserController>().userId.value;
    // @ 自己没有意义
    final candidates = (members?.values ?? const <GroupMember>[])
        .where((m) => m.userId != myId)
        .toList();

    // 「@全体」在后端受群成员策略约束（可@全体开关），这里按当前用户是否是管理员来展示；
    // 即便展示了，最终仍以服务端校验为准。
    final canMentionAll = widget.controller.group.hasAdminPermission(chat.toId);

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppSizes.radius16)),
      ),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => Container(
          padding: const EdgeInsets.all(AppSizes.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'chat.select_mention'.tr,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: AppSizes.spacing16),
              Expanded(
                child: candidates.isEmpty && !canMentionAll
                    ? Center(child: Text('chat.no_mentionable'.tr))
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: candidates.length + (canMentionAll ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (canMentionAll && index == 0) {
                            return ListTile(
                              leading: const CircleAvatar(
                                  child: Icon(Icons.campaign_outlined)),
                              title: Text('chat.mention_all'.tr),
                              onTap: () => _insertMention(
                                  'chat.mention_all'.tr, _mentionAllId),
                            );
                          }

                          final member =
                              candidates[index - (canMentionAll ? 1 : 0)];
                          return ListTile(
                            leading:
                                const CircleAvatar(child: Icon(Icons.person)),
                            title: Text(member.displayName),
                            onTap: () => _insertMention(
                              member.displayName,
                              member.userId,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- UI 构建函数 ---

  /// 输入胶囊：填充式圆角、随内容 1~5 行自适应增高，主色光标。
  Widget _buildInputField() {
    final colors = AppColors.themed;
    return Container(
      constraints: const BoxConstraints(minHeight: _minInputHeight),
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(_inputRadius),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing14),
      alignment: Alignment.center,
      child: TextField(
        controller: _richTextController,
        focusNode: _focusNode,
        readOnly: _isReadOnly,
        // 关键：true 时不会唤起系统键盘，但仍可聚焦显示光标
        showCursor: true,
        onTap: _onInputTap,
        enableInteractiveSelection: true,
        cursorColor: AppColors.primary,
        cursorWidth: 1.5,
        cursorRadius: const Radius.circular(1),
        minLines: 1,
        maxLines: 5,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        decoration: InputDecoration(
          hintText: 'chat.input_message'.tr,
          hintStyle: TextStyle(
            color: colors.textHint,
            fontSize: AppSizes.font15,
          ),
          // 聚焦时的蓝色边框来自全局 inputDecorationTheme.focusedBorder，
          // 只设 border 不够——各状态边框都要显式清掉，胶囊背景由外层 Container 提供。
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          filled: false,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(vertical: AppSizes.spacing8),
        ),
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: AppSizes.font15,
          height: 1.35,
        ),
      ),
    );
  }

  /// 圆形图标按钮：统一的点击区与波纹，工具栏图标复用。
  Widget _circleIconButton({
    required IconData icon,
    required VoidCallback onTap,
    Color? color,
    String? tooltip,
  }) {
    final button = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: _iconButtonSize,
          height: _iconButtonSize,
          child: Icon(
            icon,
            size: _iconSize,
            color: color ?? AppColors.themed.textSecondary,
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  /// 右侧动作区：有文字时是「发送」胶囊键，否则是表情 + 附件圆形按钮。
  Widget _buildButtons() {
    return AnimatedSwitcher(
      duration: _animationDuration,
      transitionBuilder: (child, animation) {
        return ScaleTransition(scale: animation, child: child);
      },
      child: _hasText ? _buildSendButton() : _buildActionIcons(),
    );
  }

  /// 发送键：主色填充胶囊，圆角与输入框一致。
  Widget _buildSendButton() {
    return Padding(
      key: const ValueKey('send'),
      padding: const EdgeInsets.only(left: AppSizes.spacing4),
      child: Material(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(_inputRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _handleSend,
          child: Container(
            height: _minInputHeight,
            constraints: const BoxConstraints(minWidth: 60),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
            child: Text(
              'chat.send'.tr,
              style: const TextStyle(
                color: AppColors.white,
                fontSize: AppSizes.font15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 表情 / 附件圆形按钮。表情面板打开时图标切换成键盘，提示可切回打字。
  Widget _buildActionIcons() {
    return Row(
      key: const ValueKey('icons'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _circleIconButton(
          icon: _showEmojiPicker
              ? Icons.keyboard_alt_outlined
              : Icons.emoji_emotions_outlined,
          onTap: _toggleEmojiPicker,
          tooltip: _showEmojiPicker ? 'chat.keyboard'.tr : 'chat.emoji'.tr,
        ),
        _circleIconButton(
          icon: _showAttachmentPanel
              ? Icons.cancel_outlined
              : Icons.add_circle_outline,
          onTap: _toggleAttachmentPanel,
          tooltip: 'more'.tr,
        ),
      ],
    );
  }

  /// 发送当前文本并复位输入状态（供发送键与后续可能的回车发送复用）。
  void _handleSend() {
    final text = _richTextController.text.trim();
    if (text.isEmpty) return;

    // 单条消息最大长度：读服务端下发的 im.message.max-length（clientConfig，标 BOTH）。
    // 按 UTF-16 码元计数与后端 String.length() 同口径，客户端即时拦截（平台亦强校验）。
    final maxLength = ClientConfigStore.maxMessageLength;
    if (text.length > maxLength) {
      Get.snackbar(
        'info'.tr,
        '单条消息最大长度为 $maxLength',
        snackPosition: SnackPosition.TOP,
        duration: const Duration(seconds: 2),
      );
      return;
    }

    // 提及必须跟着这条消息一起发出去，否则服务端收不到任何 @ 信息
    final replyTo = widget.controller.message.replyingTo.value;
    widget.controller.sendMessage(
      text,
      mentionedUserIds: _resolveMentionedUserIds(),
      mentionAll: _mentionAll,
      replyTo: replyTo,
    );

    _richTextController.clear();
    _clearMentions();
    widget.controller.message.cancelReply();
    // 保持焦点以便继续输入，不隐藏键盘
    FocusScope.of(context).requestFocus(_focusNode);
  }

  // ==================== 附件面板（微信式「+」宫格） ====================

  /// 切换附件宫格面板：与表情面板互斥，打开时收起系统键盘（保留输入内容）。
  void _toggleAttachmentPanel() {
    if (_showAttachmentPanel) {
      setState(() => _showAttachmentPanel = false);
      return;
    }
    _lastSelection = _richTextController.selection;
    setState(() {
      _showAttachmentPanel = true;
      _showEmojiPicker = false;
      _isReadOnly = false;
    });
    // 收起键盘，让宫格面板占据键盘区域
    FocusScope.of(context).unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  /// 附件宫格项：图标 + 文案 + 点击回调。
  List<_AttachAction> get _attachActions => [
        _AttachAction(Icons.image_outlined, 'chat.photo'.tr, _pickAndSendImage),
        _AttachAction(
            Icons.photo_camera_outlined, 'chat.shoot'.tr, _captureAndSendImage),
        _AttachAction(
            Icons.videocam_outlined, 'chat.video'.tr, _pickAndSendVideo),
        _AttachAction(
            Icons.insert_drive_file_outlined, 'chat.file'.tr, _pickAndSendFile),
        _AttachAction(Icons.location_on_outlined, 'chat.location'.tr,
            _pickAndSendLocation),
        _AttachAction(Icons.share_location_outlined, 'map.share_title'.tr,
            _startLocationShare),
        // 下面一排（红包/转账/语音输入）暂未接入，先隐藏，接好后再放开：
        // _AttachAction(Icons.card_giftcard_outlined, 'chat.red_packet'.tr, () => _comingSoon('chat.red_packet'.tr)),
        // _AttachAction(Icons.swap_horiz, 'chat.transfer'.tr, () => _comingSoon('chat.transfer'.tr)),
        // _AttachAction(Icons.keyboard_voice_outlined, 'chat.voice_input'.tr, _switchToVoiceInput),
      ];

  /// 微信式宫格面板：4 列自动分页，超过一页时底部显示分页圆点。
  Widget _buildAttachmentPanel() {
    final colors = AppColors.themed;
    final actions = _attachActions;
    const perPage = 8; // 4 列 × 2 行
    final pageCount = (actions.length / perPage).ceil();

    return Container(
      height: _emojiPickerHeight,
      color: colors.cardSurface,
      padding: const EdgeInsets.only(top: AppSizes.spacing12),
      child: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _attachPageController,
              onPageChanged: (i) => setState(() => _attachPage = i),
              itemCount: pageCount,
              itemBuilder: (context, page) {
                final start = page * perPage;
                final pageItems = actions.skip(start).take(perPage).toList();
                return GridView.count(
                  crossAxisCount: 4,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSizes.spacing12),
                  mainAxisSpacing: AppSizes.spacing8,
                  childAspectRatio: 0.9,
                  children: pageItems.map(_buildAttachCell).toList(),
                );
              },
            ),
          ),
          if (pageCount > 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSizes.spacing8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  pageCount,
                  (i) => AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(
                        horizontal: AppSizes.spacing4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _attachPage
                          ? colors.textSecondary
                          : colors.divider,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 单个宫格：白底圆角卡片 + 图标，下方灰色文案（仿微信）。
  Widget _buildAttachCell(_AttachAction action) {
    final colors = AppColors.themed;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: colors.inputFill,
          borderRadius: BorderRadius.circular(AppSizes.radius12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              setState(() => _showAttachmentPanel = false);
              action.onTap();
            },
            child: SizedBox(
              width: 56,
              height: 56,
              child: Icon(action.icon, size: 28, color: colors.textPrimary),
            ),
          ),
        ),
        const SizedBox(height: AppSizes.spacing6),
        Text(
          action.label,
          style: TextStyle(fontSize: AppSizes.font12, color: colors.textHint),
        ),
      ],
    );
  }

  /// 位置：选点页选择后发送位置消息(仿微信)。
  Future<void> _pickAndSendLocation() async {
    final picked =
        await Get.to<PickedLocation>(() => const LocationPickerPage());
    if (picked == null) return;
    await widget.controller.sendLocationMessage(
      title: picked.title,
      address: picked.address,
      latitude: picked.latitude,
      longitude: picked.longitude,
    );
  }

  /// 实时位置共享：先发会话内信令卡片(301,微信同款入口提示),再进共享地图页。
  Future<void> _startLocationShare() async {
    final chat = widget.controller.currentChat.value;
    final chatId = chat?.chatId;
    if (chatId == null) return;
    unawaited(widget.controller
        .sendLocationShareSignal(sessionId: chatId.toString(), status: 'start')
        .then((_) {}, onError: (_) {}));
    await Get.to(() => LocationSharePage(
        sessionId: chatId.toString(), ownerId: UserController.to.userId.value));
  }

  Future<void> _pickAndSendImage() async {
    if (!_ensureImageEnabled()) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    await widget.controller.sendImageMessage(File(picked.path));
  }

  /// 拍摄：调用系统相机拍照并作为图片消息发送。
  Future<void> _captureAndSendImage() async {
    if (!_ensureImageEnabled()) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.camera);
    if (picked == null) return;
    await widget.controller.sendImageMessage(File(picked.path));
  }

  /// 图片消息开关（im.message.image.enabled，clientConfig 标 BOTH）：关闭时即时拦截并提示（平台亦拒收）。
  bool _ensureImageEnabled() {
    if (ClientConfigStore.imageEnabled) return true;
    Get.snackbar(
      'info'.tr,
      '图片消息已关闭',
      snackPosition: SnackPosition.TOP,
      duration: const Duration(seconds: 2),
    );
    return false;
  }

  Future<void> _pickAndSendVideo() async {
    final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (picked == null) return;
    await widget.controller.sendVideoFileMessage(File(picked.path));
  }

  Future<void> _pickAndSendFile() async {
    final result = await FilePicker.platform.pickFiles();
    final path = result?.files.single.path;
    if (path == null) return;
    await widget.controller.sendFileMessage(File(path));
  }

  void _hideEmojiPicker() {
    if (!_showEmojiPicker && !_showAttachmentPanel) return;
    setState(() {
      _showEmojiPicker = false;
      _showAttachmentPanel = false;
      _isReadOnly = false;
    });
  }

  /// 表情面板：emoji / 收藏 / 各表情包，统一底部 tab 栏（见 [StickerPanel]）
  Widget _buildEmojiPicker() {
    return StickerPanel(
      canSend: _richTextController.text.trim().isNotEmpty,
      onEmojiSelected: (emoji) {
        _insertEmoji(emoji);
        // 保持面板打开且输入框处于 readOnly（光标可见但不弹键盘）
        setState(() {
          _showEmojiPicker = true;
          _isReadOnly = true;
        });
      },
      onDelete: _deleteLastGrapheme,
      onSend: () {
        _handleSend();
        setState(() {}); // 发送后刷新发送键的可用态
      },
      onStickerSelected: (sticker) {
        widget.controller.sendStickerMessage(sticker);
        _hideEmojiPicker();
      },
    );
  }

  /// 语音 / 键盘 模式切换按钮
  Widget _buildVoiceToggle() {
    return _circleIconButton(
      icon: _voiceMode ? Icons.keyboard_alt_outlined : Icons.mic_none,
      tooltip: _voiceMode ? 'chat.keyboard'.tr : 'chat.voice'.tr,
      onTap: () {
        _hideEmojiPicker();
        setState(() => _voiceMode = !_voiceMode);
        if (_voiceMode) {
          FocusScope.of(context).unfocus();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;
    // 整块用 cardSurface 铺底（含底部安全区），配合内层 SafeArea(top:false)：
    // 输入胶囊、面板、底部手势条区域连成一片同色背景，不再出现「输入区与底部脱离、少一块」。
    return Container(
      color: colors.cardSurface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Obx(() {
              final reply = widget.controller.message.replyingTo.value;
              if (reply == null) return const SizedBox.shrink();
              final preview = reply.getMessageBodyText().trim();
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(
                  AppSizes.spacing16,
                  AppSizes.spacing8,
                  AppSizes.spacing8,
                  AppSizes.spacing4,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: AppSizes.spacing8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'chat.replying'.tr,
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: AppSizes.font12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: AppSizes.font13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.controller.message.cancelReply,
                      icon: Icon(Icons.close, size: 18, color: colors.textHint),
                    ),
                  ],
                ),
              );
            }),
            Container(
              // 顶部一条极细分隔线，把输入区与消息列表分层
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colors.divider, width: 0.5),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(
                AppSizes.spacing8,
                AppSizes.spacing8,
                AppSizes.spacing8,
                AppSizes.spacing8,
              ),
              child: Row(
                // 底部对齐：输入框多行增高时，两侧按钮贴着底边
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _buildVoiceToggle(),
                  const SizedBox(width: AppSizes.spacing4),
                  Expanded(
                    child: _voiceMode
                        ? VoiceRecorderButton(
                            height: _minInputHeight,
                            onRecorded: (file, durationSec) => widget.controller
                                .sendAudioMessage(file,
                                    durationSec: durationSec),
                          )
                        : _buildInputField(),
                  ),
                  const SizedBox(width: AppSizes.spacing4),
                  // 语音模式下不需要 emoji/发送/附件按钮
                  if (!_voiceMode) _buildButtons(),
                ],
              ),
            ),
            // 表情/附件面板：用 AnimatedSize 让高度 0↔面板高平滑过渡（此前 if 直接挂载=硬弹入/消失，
            // 与键盘缓降节奏不一致）。两面板互斥，收起态用满宽零高占位，仅动画高度、不动宽度。
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _showEmojiPicker
                  ? _buildEmojiPicker()
                  : (_showAttachmentPanel
                      ? _buildAttachmentPanel()
                      : const SizedBox(width: double.infinity)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 附件宫格项数据。
class _AttachAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _AttachAction(this.icon, this.label, this.onTap);
}
