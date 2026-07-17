import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../models/message_receive.dart';
import '../icon/icon_font.dart';
import '../../../controller/chat_controller.dart';
import 'bubble_frame.dart';

/// 文件消息气泡组件，显示聊天中的文件消息
/// 特性：
/// - 显示文件图标、名称、大小，点击交由系统打开。
/// - 根据 [isMe] 调整气泡样式（左右对齐、颜色）。
/// - 左右布局、头像、昵称时间行统一由 [BubbleFrame] 提供。
class FileBubble extends StatelessWidget {
  // 常量定义
  static const _bubblePadding = EdgeInsets.all(AppSizes.spacing12); // 气泡内边距
  static const _iconSize = AppSizes.iconLarge; // 文件图标尺寸
  static const _nameStyle = TextStyle(
      fontSize: AppSizes.font14, fontWeight: FontWeight.w500); // 文件名样式
  static final _sizeStyle = TextStyle(
      fontSize: AppSizes.font12, color: AppColors.themed.textSecondary); // 文件大小样式
  static const _spacing = AppSizes.spacing8; // 水平间距

  final IMessage message; // 消息对象
  final bool isMe; // 是否为当前用户发送
  final String name; // 用户名称
  final String avatar; // 用户头像 URL

  const FileBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.name,
    required this.avatar,
  });

  FileMessageBody? get fileBody =>
      FileMessageBody.fromMessageBody(message.messageBody);

  @override
  Widget build(BuildContext context) {
    final fileBody = this.fileBody;
    if (fileBody == null) {
      return const SizedBox.shrink();
    }

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      onResend: () => Get.find<ChatController>().resendMessage(message),
      child: _buildBubbleContent(context, fileBody),
    );
  }

  // --- UI 构建方法 ---

  /// 构建气泡内容（文件信息、操作按钮）
  Widget _buildBubbleContent(BuildContext context, FileMessageBody fileBody) {
    return Column(
      crossAxisAlignment:
          isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        /// 文件气泡
        GestureDetector(
          onTap: () => _openFile(fileBody),
          child: Container(
            padding: _bubblePadding,
            decoration: BoxDecoration(
              color:
                  isMe ? AppColors.primary.withValues(alpha: 0.1) : AppColors.themed.cardSurface,
              // 四角统一圆角，与图片/视频气泡一致（不再用不对称尖尾角）
              borderRadius: BorderRadius.circular(AppSizes.radius12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                /// 文件图标
                Iconfont.buildIcon(
                  icon: _getFileIcon(fileBody.suffix ?? ''),
                  size: _iconSize,
                  color: isMe ? AppColors.primary : AppColors.themed.textPrimary,
                ),
                const SizedBox(width: _spacing),

                /// 文件信息
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileBody.name ?? 'bubble.unknown_file'.tr,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w500) ??
                            _nameStyle,
                      ),
                      const SizedBox(height: AppSizes.spacing2),
                      Text(
                        _formatFileSize(fileBody.size ?? 0),
                        style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.themed.textSecondary) ??
                            _sizeStyle,
                      ),
                    ],
                  ),
                ),

              ],
            ),
          ),
        ),
      ],
    );
  }

  // --- 逻辑处理方法 ---

  /// 获取文件图标（基于文件扩展名）
  IconData _getFileIcon(String suffix) {
    return Iconfont.fromFileExtension(suffix.toLowerCase());
  }

  /// 格式化文件大小
  String _formatFileSize(int size) {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  /// 打开文件：交给系统（浏览器 / 对应 App）处理。
  ///
  /// 之前这里只是弹一个「即将打开文件」的提示，实际什么都不做。
  Future<void> _openFile(FileMessageBody fileBody) async {
    final url = AppConfig.getFullUrl(fileBody.path);
    if (url.isEmpty) {
      Get.snackbar('info'.tr, 'bubble.invalid_file_url'.tr);
      return;
    }

    final uri = Uri.tryParse(url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      Get.snackbar('info'.tr, 'bubble.cannot_open_file'.tr);
    }
  }
}
