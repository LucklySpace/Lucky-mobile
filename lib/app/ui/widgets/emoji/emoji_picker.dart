import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter/services.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../utils/user_scoped_storage.dart';
import '../../../models/expression_pack.dart';
import 'twemoji_text.dart';

/// Emoji 面板：原生 emoji（最近使用 + 全部），右下角悬浮「删除 / 发送」。
///
/// **只负责 emoji**——图片表情（收藏 / 表情包）由 [StickerPanel] 的其他 tab 承载，
/// 数据源是后端 `/api/v1/sticker/**`，与这里的本地 emoji 是两条链路。
/// 本组件只作为 [StickerPanel] 的一页使用，不单独对外。
class EmojiPicker extends StatefulWidget {
  final ValueChanged<String> onEmojiSelected; // 选中一个 emoji（回传 unicode 字符）
  final VoidCallback onDelete; // 删除按钮

  /// 发送按钮回调。为 null 时不显示发送键（保持只有删除的旧行为）。
  final VoidCallback? onSend;

  /// 输入框是否有内容——决定发送键是否可点
  final bool canSend;

  const EmojiPicker({
    super.key,
    required this.onEmojiSelected,
    required this.onDelete,
    this.onSend,
    this.canSend = false,
  });

  @override
  State<EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends State<EmojiPicker> {
  static const _recentKey = 'recent_emojis';
  static const _maxRecentEmojis = 8;
  static const _columns = 8;
  static const _gridPadding = EdgeInsets.symmetric(
    horizontal: AppSizes.spacing8,
    vertical: AppSizes.spacing4,
  );

  final _emojis = <String>[]; // 全部 emoji（unicode 字符）
  var _recent = <String>[]; // 最近使用
  var _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _recent = _loadRecent();
    await _loadEmojis();
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;

    return Stack(
      children: [
        if (_loading)
          Center(child: Text('emoji.loading'.tr))
        else
          SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: _deleteButtonSize),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader('emoji.recent'.tr),
                _recent.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: AppSizes.spacing16),
                        child: Center(
                          child: Text('emoji.no_recent'.tr,
                              style: TextStyle(color: colors.textHint)),
                        ),
                      )
                    : _grid(_recent),
                _sectionHeader('emoji.all'.tr),
                _grid(_emojis),
              ],
            ),
          ),

        // 删除 + 发送 固定在右下角（微信同款：选完表情不必再去够输入框的发送键）
        Positioned(
          right: AppSizes.spacing8,
          bottom: AppSizes.spacing8,
          child: Row(
            children: [
              _actionButton(
                onTap: widget.onDelete,
                background: AppColors.themed.pageBackground,
                child: Icon(Icons.backspace_outlined,
                    color: AppColors.themed.textPrimary,
                    size: AppSizes.iconMedium),
              ),
              if (widget.onSend != null) ...[
                const SizedBox(width: AppSizes.spacing8),
                _actionButton(
                  // 无内容时置灰不可点，而不是点了没反应
                  onTap: widget.canSend ? widget.onSend : null,
                  background: widget.canSend
                      ? AppColors.primary
                      : AppColors.themed.pageBackground,
                  child: Text(
                    'chat.send'.tr,
                    style: TextStyle(
                      fontSize: AppSizes.font14,
                      fontWeight: FontWeight.w500,
                      color: widget.canSend
                          ? AppColors.textWhite
                          : AppColors.themed.textHint,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 底部为悬浮的「删除 / 发送」预留的滚动内边距。
  /// 按钮高 36 + 上下各 8 间距 = 52，再留 8 余量，保证滚到底时最后一行表情不被压住。
  static const _deleteButtonSize = 60.0;

  /// 右下角圆角操作键（删除 / 发送）。[onTap] 为 null 时禁用。
  Widget _actionButton({
    required VoidCallback? onTap,
    required Color background,
    required Widget child,
  }) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSizes.radius8),
        child: Container(
          height: 36,
          constraints: const BoxConstraints(minWidth: 52),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSizes.spacing12, AppSizes.spacing8, AppSizes.spacing12, 0),
      child: Text(
        title,
        // 分区标题是说明性文字，用次级灰；此前用品牌蓝，容易被误当成可点入口
        style: TextStyle(
          fontSize: AppSizes.font13,
          color: AppColors.themed.textHint,
        ),
      ),
    );
  }

  Widget _grid(List<String> emojis) {
    return GridView.builder(
      padding: _gridPadding,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: emojis.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1,
      ),
      itemBuilder: (context, index) {
        final emoji = emojis[index];
        return GestureDetector(
          onTap: () => _onTap(emoji),
          behavior: HitTestBehavior.opaque,
          // Twemoji 图片渲染，跨端字形一致（无资源时 TwemojiImage 内部回退原生）
          child: Center(child: TwemojiImage(emoji, size: 26)),
        );
      },
    );
  }

  void _onTap(String emoji) {
    _recent.remove(emoji);
    _recent.insert(0, emoji);
    if (_recent.length > _maxRecentEmojis) {
      _recent = _recent.sublist(0, _maxRecentEmojis);
    }
    setState(() {});
    _saveRecent();
    widget.onEmojiSelected(emoji);
  }

  // ==================== 数据 ====================

  Future<void> _loadEmojis() async {
    try {
      final raw = await rootBundle.loadString(AppConfig.emojiPath);
      final data = jsonDecode(raw);
      final pack = ExpressionPack.fromJson(data);
      _emojis
        ..clear()
        ..addAll(pack.expressions
            .map((e) => e.unicode)
            .whereType<String>()
            .where((u) => u.isNotEmpty));
    } catch (e) {
      debugPrint('❌ 加载 emoji 失败: $e');
    }
  }

  List<String> _loadRecent() {
    try {
      // 按用户分桶：切号后 B 不会看到 A 的最近使用表情
      final stored = UserScopedStorage.read<List>(_recentKey);
      if (stored == null) return [];
      // 兼容旧格式：老版本存的是 Expression.toJson()（Map，取 unicode 字段），新版直接存字符串
      return stored
          .map((e) => e is Map ? e['unicode']?.toString() ?? '' : e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('❌ 加载最近使用表情失败: $e');
      return [];
    }
  }

  Future<void> _saveRecent() async {
    try {
      await UserScopedStorage.write(_recentKey, _recent);
    } catch (e) {
      debugPrint('❌ 保存最近使用表情失败: $e');
    }
  }
}
