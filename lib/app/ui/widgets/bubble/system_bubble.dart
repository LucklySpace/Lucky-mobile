import 'package:flutter/material.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../utils/date.dart';
import '../../../models/message_receive.dart';

/// 系统消息气泡组件，展示系统通知的时间和内容
/// 特性：
/// - 显示格式化的消息时间和系统消息文本。
/// - 使用灰色背景和圆角容器，视觉上与聊天消息区分。
class SystemMessageBubble extends StatelessWidget {
  // 常量定义
  static const _padding = EdgeInsets.symmetric(
      horizontal: AppSizes.spacing8, vertical: AppSizes.spacing8); // 外边距
  static const _contentPadding = EdgeInsets.all(AppSizes.spacing8); // 内容内边距
  static final _borderRadius = AppSizes.radius8; // 圆角半径
  static final _timeStyle =
      TextStyle(fontSize: AppSizes.font12, color: AppColors.themed.textHint); // 时间样式
  static final _messageStyle =
      TextStyle(fontSize: AppSizes.font12, color: AppColors.themed.textHint); // 消息样式
  static const _defaultText = '无消息内容'; // 默认消息文本
  static const _timeFormat = 'yy/MM/dd'; // 时间格式
  static const _spacing = AppSizes.spacing4; // 时间与内容间距

  final IMessage message; // 系统消息数据

  SystemMessageBubble({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          /// 消息时间
          //_buildTimeLabel(),
          SizedBox(height: _spacing),

          /// 消息内容
          _buildMessageContent(),
        ],
      ),
    );
  }

  // --- UI 构建方法 ---

  /// 构建时间标签
  Widget _buildTimeLabel() {
    return Text(
      DateUtil.getTimeToDisplay(message.messageTime ?? 0, _timeFormat, true),
      style: _timeStyle,
      textAlign: TextAlign.center,
    );
  }

  /// 构建消息内容容器
  Widget _buildMessageContent() {
    final text = _resolveDisplayText();
    return Container(
      padding: _contentPadding,
      decoration: BoxDecoration(
        color: AppColors.transparent,
        borderRadius: BorderRadius.circular(_borderRadius),
      ),
      child: Text(
        text.isNotEmpty ? text : _defaultText,
        style: _messageStyle,
        textAlign: TextAlign.center,
      ),
    );
  }

  /// 系统提示 / 群操作等居中灰字消息的统一文案解析
  String _resolveDisplayText() {
    final body = message.messageBody;
    if (body is SystemMessageBody) {
      return body.text?.trim() ?? '';
    }
    if (body is GroupOperationMessageBody) {
      return body.description?.trim().isNotEmpty == true
          ? body.description!.trim()
          : message.getMessageBodyText();
    }
    return message.getMessageBodyText();
  }
}
