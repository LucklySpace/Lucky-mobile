import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../widgets/icon/icon_font.dart';

/// 多语言设置页面
class LanguageSettingPage extends StatefulWidget {
  const LanguageSettingPage({super.key});

  @override
  State<LanguageSettingPage> createState() => _LanguageSettingPageState();
}

class _LanguageSettingPageState extends State<LanguageSettingPage> {
  // 当前选择的语言
  late String _selectedLanguage;
  final GetStorage _storage = GetStorage();

  // 支持的语言列表
  final List<Map<String, String>> _languages = [
    {'code': 'zh_CN', 'name': '简体中文'},
    {'code': 'en_US', 'name': 'English'},
  ];

  @override
  void initState() {
    super.initState();
    final locale = Get.locale;
    final current = locale == null
        ? _storage.read<String>('app_locale')
        : '${locale.languageCode}_${locale.countryCode}';
    _selectedLanguage = current == 'en_US' ? 'en_US' : 'zh_CN';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: _buildAppBar(),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSizes.spacing12),
        children: [
          _buildLanguageGroup(),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text('language.title'.tr),
      centerTitle: true,
      backgroundColor: AppColors.themed.cardSurface,
      elevation: 0,
      leading: IconButton(
        icon: Icon(Icons.arrow_back_ios_new,
            color: AppColors.themed.textPrimary, size: 20),
        onPressed: Get.back,
      ),
    );
  }

  Widget _buildLanguageGroup() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing16),
      decoration: BoxDecoration(
        color: AppColors.themed.cardSurface,
        borderRadius: BorderRadius.circular(AppSizes.radius12),
      ),
      child: Column(
        children: _languages.asMap().entries.map((entry) {
          final index = entry.key;
          final language = entry.value;
          final isSelected = language['code'] == _selectedLanguage;

          return Column(
            children: [
              _buildLanguageItem(language, isSelected),
              if (index < _languages.length - 1)
                Divider(height: 1, indent: 20, color: AppColors.themed.divider),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _buildLanguageItem(Map<String, String> language, bool isSelected) {
    return InkWell(
      onTap: () => _selectLanguage(language['code']!),
      borderRadius: BorderRadius.circular(AppSizes.radius12),
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.spacing16, vertical: AppSizes.spacing16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                language['name']!,
                style: TextStyle(
                  fontSize: AppSizes.font16,
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.themed.textPrimary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Iconfont.fromName('chenggong'),
                color: AppColors.primary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectLanguage(String code) async {
    if (code == _selectedLanguage) return;
    final parts = code.split('_');
    final locale = Locale(parts.first, parts.length > 1 ? parts[1] : null);
    await Get.updateLocale(locale);
    await _storage.write('app_locale', code);
    if (!mounted) return;
    setState(() {
      _selectedLanguage = code;
    });
    Get.snackbar(
      'info'.tr,
      'language.changed'.tr,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: AppColors.themed.cardSurface.withValues(alpha: 0.9),
      colorText: AppColors.themed.textPrimary,
    );
  }
}
