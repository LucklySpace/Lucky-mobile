import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../api/api_service.dart';

class AIChatPage extends StatefulWidget {
  const AIChatPage({super.key});

  @override
  State<AIChatPage> createState() => _AIChatPageState();
}

class _AIChatPageState extends State<AIChatPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<({bool isUser, String text})> _messages = [];
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _messages.add((isUser: false, text: 'ai.greeting'.tr));
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _messages.add((isUser: true, text: text));
      _input.clear();
      _sending = true;
    });
    _scrollToEnd();

    final response = await ApiService.to.askAi(text);
    if (!mounted) return;
    setState(() {
      _messages.add((
        isUser: false,
        text: response.isSuccess && response.data?.isNotEmpty == true
            ? response.data!
            : (response.message.isEmpty ? 'ai.failed'.tr : response.message),
      ));
      _sending = false;
    });
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;
    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: Text('ai.title'.tr),
        backgroundColor: colors.cardSurface,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(AppSizes.spacing16),
                itemCount: _messages.length + (_sending ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == _messages.length) {
                    return const Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.all(AppSizes.spacing12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }
                  final message = _messages[index];
                  return Align(
                    alignment: message.isUser
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 320),
                      margin: const EdgeInsets.only(bottom: AppSizes.spacing10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSizes.spacing14,
                        vertical: AppSizes.spacing10,
                      ),
                      decoration: BoxDecoration(
                        color: message.isUser
                            ? AppColors.primary.withValues(alpha: 0.16)
                            : colors.cardSurface,
                        borderRadius: BorderRadius.circular(AppSizes.radius12),
                      ),
                      child: SelectableText(
                        message.text,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: AppSizes.font15,
                          height: 1.4,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              color: colors.cardSurface,
              padding: const EdgeInsets.all(AppSizes.spacing8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'ai.input_hint'.tr,
                        filled: true,
                        fillColor: colors.inputFill,
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppSizes.radius12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send_rounded),
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
