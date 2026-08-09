import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/sticker_controller.dart';
import '../../../models/sticker.dart';
import '../dialog/app_dialog.dart';
import 'emoji_picker.dart';
import 'twemoji_text.dart';

/// 表情面板（微信式）。
///
/// 一条**统一的底部 tab 栏**串起三类内容（对齐 lucky-client 的 `components/Sticker`）：
/// - `emoji`：原生 emoji（最近使用 + 所有表情），点选**插入文本**，右下角有删除/发送；
/// - `favorites`（♥）：我收藏的单张图片表情，首格是「+」添加，长按可移除；
/// - 每个已收藏的表情包各占一个 tab（封面图），点选**直接发送**。
///
/// 与旧版的区别：旧版是 emoji / 表情包 两个 Tab，表情包内部再嵌一层分组切换，
/// 层级绕且面板矮（250）。这里拍平成一条 tab 栏，并加高到 [_panelHeight]。
class StickerPanel extends StatefulWidget {
  const StickerPanel({
    super.key,
    required this.onEmojiSelected,
    required this.onDelete,
    required this.onSend,
    required this.onStickerSelected,
    this.canSend = false,
  });

  /// 选中 emoji（插入到输入框）
  final ValueChanged<String> onEmojiSelected;

  /// 删除输入框末尾字符
  final VoidCallback onDelete;

  /// 发送当前输入框内容
  final VoidCallback onSend;

  /// 选中图片表情（直接作为 sticker 消息发出）
  final ValueChanged<Sticker> onStickerSelected;

  /// 输入框是否有内容——决定发送按钮是否可用
  final bool canSend;

  /// 面板高度。比旧版 250 明显加高，一屏能多露一行多表情，接近微信观感。
  static const double panelHeight = 320;

  @override
  State<StickerPanel> createState() => _StickerPanelState();
}

/// 当前选中的 tab：emoji / 收藏 / 某个表情包
enum _TabKind { emoji, favorites, pack }

class _StickerPanelState extends State<StickerPanel> {
  static const String _emojiTabIcon = '😀';

  final StickerController _controller = Get.find<StickerController>();

  _TabKind _kind = _TabKind.emoji;
  String? _activePackId;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _controller.loadPanel();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: StickerPanel.panelHeight,
      child: Container(
        color: AppColors.themed.cardSurface,
        child: Column(
          children: [
            Expanded(child: _buildContent()),
            Divider(height: 1, color: AppColors.themed.divider),
            _buildTabBar(),
          ],
        ),
      ),
    );
  }

  // ==================== 内容区 ====================

  Widget _buildContent() {
    switch (_kind) {
      case _TabKind.emoji:
        // emoji 页自带「最近使用 / 所有表情」分区与删除按钮
        return EmojiPicker(
          onEmojiSelected: widget.onEmojiSelected,
          onDelete: widget.onDelete,
          onSend: widget.onSend,
          canSend: widget.canSend,
        );
      case _TabKind.favorites:
        return _buildFavorites();
      case _TabKind.pack:
        return _buildPack();
    }
  }

  Widget _buildFavorites() {
    return Obx(() {
      final favorites = _controller.favorites;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
              child: _sectionTitle('sticker.section_favorite'.tr)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
                AppSizes.spacing12, 0, AppSizes.spacing12, AppSizes.spacing12),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: AppSizes.spacing12,
                crossAxisSpacing: AppSizes.spacing12,
              ),
              delegate: SliverChildBuilderDelegate(
                // 首格固定为「+」添加入口
                (context, index) => index == 0
                    ? _buildAddCell()
                    : _buildFavoriteCell(favorites[index - 1]),
                childCount: favorites.length + 1,
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _buildPack() {
    return Obx(() {
      final packId = _activePackId;
      if (packId == null) return const SizedBox.shrink();
      final pack = _controller.collectedPacks
          .firstWhereOrNull((p) => p.packId == packId);
      final stickers = _controller.stickersByPack[packId];

      if (stickers == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (stickers.isEmpty) {
        return _emptyHint('sticker.pack_empty'.tr);
      }

      return CustomScrollView(
        slivers: [
          if (pack != null) SliverToBoxAdapter(child: _sectionTitle(pack.name)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
                AppSizes.spacing12, 0, AppSizes.spacing12, AppSizes.spacing12),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: AppSizes.spacing12,
                crossAxisSpacing: AppSizes.spacing12,
                // 略高于宽：给表情名称留一行（图五微信同款）
                childAspectRatio: 0.8,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => _buildPackCell(stickers[index]),
                childCount: stickers.length,
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSizes.spacing16, AppSizes.spacing12,
          AppSizes.spacing16, AppSizes.spacing8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppSizes.font13,
          color: AppColors.themed.textHint,
        ),
      ),
    );
  }

  Widget _emptyHint(String text) {
    return Center(
      child: Text(text,
          style: TextStyle(
              fontSize: AppSizes.font14, color: AppColors.themed.textHint)),
    );
  }

  // ==================== 单元格 ====================

  Widget _buildAddCell() {
    return InkWell(
      onTap: _uploading ? null : _pickAndAddFavorite,
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: DottedBorderBox(
        child: _uploading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.add, color: AppColors.themed.textHint, size: 26),
      ),
    );
  }

  Widget _buildFavoriteCell(Sticker sticker) {
    return InkWell(
      onTap: () => widget.onStickerSelected(sticker),
      // 长按移除：与微信长按管理一致，避免为「删除」单开一个管理页
      onLongPress: () => _confirmRemoveFavorite(sticker),
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: _stickerImage(sticker.fullUrl),
    );
  }

  Widget _buildPackCell(Sticker sticker) {
    return InkWell(
      onTap: () => widget.onStickerSelected(sticker),
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: Column(
        children: [
          Expanded(child: _stickerImage(sticker.fullUrl)),
          if (sticker.name.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              sticker.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: AppSizes.font12, color: AppColors.themed.textHint),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stickerImage(String url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      child: CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.contain,
        placeholder: (_, __) =>
            Container(color: AppColors.themed.pageBackground),
        errorWidget: (_, __, ___) => Container(
          color: AppColors.themed.pageBackground,
          alignment: Alignment.center,
          child: Icon(Icons.broken_image_outlined,
              size: 18, color: AppColors.themed.textHint),
        ),
      ),
    );
  }

  // ==================== 底部 tab 栏 ====================

  Widget _buildTabBar() {
    return Obx(() {
      final packs = _controller.collectedPacks;
      return SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing8),
          children: [
            _tabButton(
              active: _kind == _TabKind.emoji,
              onTap: () => setState(() => _kind = _TabKind.emoji),
              child: const TwemojiImage(_emojiTabIcon, size: 22),
            ),
            _tabButton(
              active: _kind == _TabKind.favorites,
              onTap: () => setState(() => _kind = _TabKind.favorites),
              child: Icon(Icons.favorite_border,
                  size: 22, color: AppColors.themed.textPrimary),
            ),
            for (final pack in packs)
              _tabButton(
                active: _kind == _TabKind.pack && _activePackId == pack.packId,
                onTap: () => _openPack(pack.packId),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: (pack.url ?? '').isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: pack.url!,
                          width: 24,
                          height: 24,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Icon(
                              Icons.image_outlined,
                              size: 20,
                              color: AppColors.themed.textHint),
                        )
                      : Icon(Icons.image_outlined,
                          size: 20, color: AppColors.themed.textHint),
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget _tabButton({
    required bool active,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Material(
        color: active ? AppColors.themed.pageBackground : Colors.transparent,
        borderRadius: BorderRadius.circular(AppSizes.radius8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSizes.radius8),
          child: SizedBox(width: 44, child: Center(child: child)),
        ),
      ),
    );
  }

  // ==================== 交互 ====================

  void _openPack(String packId) {
    setState(() {
      _kind = _TabKind.pack;
      _activePackId = packId;
    });
    // 未加载过才拉，已缓存的直接渲染
    if (_controller.stickersByPack[packId] == null) {
      _controller.loadStickers(packId);
    }
  }

  Future<void> _pickAndAddFavorite() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    setState(() => _uploading = true);
    await _controller.addFavorite(File(picked.path));
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _confirmRemoveFavorite(Sticker sticker) async {
    final confirm = await AppDialog.danger(
      title: 'sticker.remove_favorite_title'.tr,
      content: 'sticker.remove_favorite_confirm'.tr,
      confirmText: 'delete'.tr,
    );
    if (!confirm) return;
    await _controller.removeFavorite(sticker.stickerId);
  }
}

/// 「+」添加格的虚线边框（与微信一致）。
class DottedBorderBox extends StatelessWidget {
  const DottedBorderBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedRectPainter(color: AppColors.themed.border),
      child: Center(child: child),
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  _DashedRectPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const dash = 4.0;
    const gap = 3.0;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(AppSizes.radius8),
    );
    // 沿圆角矩形路径按 dash/gap 取段，画出虚线描边
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRectPainter oldDelegate) =>
      oldDelegate.color != color;
}
