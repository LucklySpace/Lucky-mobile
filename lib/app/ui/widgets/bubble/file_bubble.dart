import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../models/message_receive.dart';
import '../../../services/download_service.dart';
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
      fontSize: AppSizes.font12,
      color: AppColors.themed.textSecondary); // 文件大小样式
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
              color: isMe
                  ? AppColors.primary.withValues(alpha: 0.1)
                  : AppColors.themed.cardSurface,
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
                  color:
                      isMe ? AppColors.primary : AppColors.themed.textPrimary,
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
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.themed.textSecondary) ??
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

  /// 打开文件：先**断点续传**下载到设备再本地打开；下载或本地打开失败则回退到外部打开远端 URL。
  ///
  /// 下载走 [DownloadService]：持久 `.part` + `Range` 续传，断网/重启可续；已下载过则幂等直接打开。
  Future<void> _openFile(FileMessageBody fileBody) async {
    final url = AppConfig.getFullUrl(fileBody.path);
    if (url.isEmpty) {
      Get.snackbar('info'.tr, 'bubble.invalid_file_url'.tr);
      return;
    }

    final fileName = fileBody.name ?? 'download';
    final progress = 0.0.obs;

    // 下载进度对话框（不可手动关闭；下载结束由代码关闭）
    Get.dialog(
      PopScope(
        canPop: false,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSizes.spacing16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Obx(() => SizedBox(
                        width: 44,
                        height: 44,
                        child: CircularProgressIndicator(
                          value: progress.value > 0 ? progress.value : null,
                        ),
                      )),
                  const SizedBox(height: AppSizes.spacing12),
                  Text('bubble.downloading'.tr),
                ],
              ),
            ),
          ),
        ),
      ),
      barrierDismissible: false,
    );

    String localPath;
    try {
      localPath = await Get.find<DownloadService>().download(
        url,
        fileName: fileName,
        onProgress: (received, total) {
          if (total > 0) progress.value = received / total;
        },
      );
    } catch (_) {
      if (Get.isDialogOpen ?? false) Get.back();
      // 下载失败 → 回退外部打开远端 URL（保持原有可用行为）
      if (!await _launchExternal(url)) {
        Get.snackbar('info'.tr, 'bubble.download_failed'.tr);
      }
      return;
    }

    if (Get.isDialogOpen ?? false) Get.back();

    // 优先本地打开；本地打开失败再回退外部打开远端 URL
    if (!await _launchExternal(Uri.file(localPath).toString())) {
      if (!await _launchExternal(url)) {
        Get.snackbar('info'.tr, 'bubble.file_saved'.tr);
      }
    }
  }

  /// 用系统外部应用打开一个 URL/本地文件；返回是否成功（异常也归为失败）。
  Future<bool> _launchExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
