import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_im/i18n/zh_CN.dart';
import 'package:flutter_im/i18n/en_US.dart';

/// i18n 词条校验。
///
/// 缺 key 时 GetX 会**静默回退为 key 字符串本身**（不报错、不抛异常），界面上直接显示
/// `group.notification` 这种原始 key —— 只能靠测试拦截。规范见 docs/i18n.md。
void main() {
  test('zh_CN 与 en_US 的 key 集合一致（无漏译）', () {
    final zhKeys = zhCN.keys.toSet();
    final enKeys = enUS.keys.toSet();

    final missingInEn = zhKeys.difference(enKeys);
    final missingInZh = enKeys.difference(zhKeys);

    expect(
      missingInEn,
      isEmpty,
      reason: 'en_US 缺失这些 key: ${missingInEn.toList()..sort()}',
    );
    expect(
      missingInZh,
      isEmpty,
      reason: 'zh_CN 缺失这些 key: ${missingInZh.toList()..sort()}',
    );
  });

  // 曾漏网：group_chat_info_page 用 'group.notification'.tr，而词典里定义的是 'group.announcement'
  // → 界面上直接显示出原始 key。对齐测试查不出这种「用了不存在的 key」，故补这条。
  test('代码中 .tr 用到的 key 必须都已定义', () {
    // 匹配 'xxx.yyy'.tr / .trParams / .trArgs；只取带点的命名空间 key，
    // 避免把普通字符串的 .trim() 等误判（\.tr[A-Za-z]* 已排除，见下 negative 断言）
    final pattern = RegExp(r"'([a-z][a-zA-Z0-9_]*(?:\.[a-zA-Z0-9_]+)+)'\.tr(?:Params|Args)?\b");
    final defined = zhCN.keys.toSet();
    final missing = <String, Set<String>>{};

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('/i18n/')) continue;
      for (final m in pattern.allMatches(entity.readAsStringSync())) {
        final key = m.group(1)!;
        if (!defined.contains(key)) {
          missing.putIfAbsent(key, () => <String>{}).add(entity.path);
        }
      }
    }

    expect(
      missing,
      isEmpty,
      reason: '这些 key 在代码中使用但词典未定义（界面会显示原始 key）:\n'
          '${missing.entries.map((e) => '  ${e.key}  ←  ${e.value.join(", ")}').join("\n")}',
    );
  });
}
