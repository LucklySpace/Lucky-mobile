import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';

class AIChatPage extends StatelessWidget {
  const AIChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('ai.title'.tr),
        backgroundColor: AppColors.primary,
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSizes.spacing10),
              children: [
                // 这里可以添加聊天记录
                Text('AI: ${'ai.greeting'.tr}'),
                // ...
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSizes.spacing8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'ai.input_hint'.tr,
                      border: OutlineInputBorder(
                        borderSide: BorderSide(color: AppColors.themed.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: AppColors.themed.border),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderSide: BorderSide(color: AppColors.primary),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.send, color: AppColors.primary),
                  onPressed: () {
                    // 发送消息的逻辑
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
