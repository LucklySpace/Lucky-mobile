import 'package:flutter_im/app/models/online_device.dart';
import 'package:flutter_im/i18n/en_US.dart';
import 'package:flutter_im/i18n/zh_CN.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OnlineDevice.fromJson', () {
    test('解析服务端 OnlineDeviceVo 载荷', () {
      final d = OnlineDevice.fromJson({
        'deviceGroup': 'DESKTOP',
        'deviceType': 'mac',
        'loginTime': 1710000000000,
        'current': true,
      });

      expect(d.deviceGroup, 'DESKTOP');
      expect(d.deviceType, 'mac');
      expect(d.loginTime, 1710000000000);
      expect(d.current, isTrue);
    });

    // 灰度期老连接的注册表记录没有 loginTime：必须能解析出来（loginTime=null），
    // 而不是抛异常让整个设备列表拉不出来。
    test('缺 loginTime 时为 null 而不是崩', () {
      final d = OnlineDevice.fromJson(
          {'deviceGroup': 'MOBILE', 'deviceType': 'android'});
      expect(d.loginTime, isNull);
      expect(d.current, isFalse);
    });

    // JSON 数字可能被序列化成字符串（网关/序列化器差异），别让它变成 null
    test('loginTime 是字符串时也能解析', () {
      final d = OnlineDevice.fromJson({
        'deviceGroup': 'WEB',
        'deviceType': 'web',
        'loginTime': '1710000000000',
      });
      expect(d.loginTime, 1710000000000);
    });

    test('字段缺失时不抛异常，且收敛到 unknown key', () {
      final d = OnlineDevice.fromJson({});
      expect(d.deviceGroup, '');
      expect(d.deviceType, '');
      expect(d.typeLabelKey, 'device.type.unknown');
      expect(d.groupLabelKey, 'device.group.unknown');
    });
  });

  // 模型只给 i18n key、不给译文：译文属展示层。硬编码中文会让英文用户看到中文设备名，
  // 而 GetX 缺 key 时静默回退成 key 本身，只有 i18n_parity_test 拦得住。
  group('i18n key', () {
    test('设备类型 → key（大小写不敏感）', () {
      String key(String t) =>
          OnlineDevice(deviceGroup: '', deviceType: t).typeLabelKey;
      expect(key('mac'), 'device.type.mac');
      expect(key('win'), 'device.type.win');
      expect(key('WEB'), 'device.type.web');
      expect(key('android'), 'device.type.android');
    });

    test('设备分组 → key（大小写不敏感）', () {
      String key(String g) =>
          OnlineDevice(deviceGroup: g, deviceType: '').groupLabelKey;
      expect(key('MOBILE'), 'device.group.mobile');
      expect(key('desktop'), 'device.group.desktop');
      expect(key('WEB'), 'device.group.web');
    });

    // 服务端将来加了新设备类型、客户端还没跟上时：必须落到 unknown，
    // 而不是拼出 'device.type.foo' 这种不存在的 key —— 那会在界面上直接显示原始 key。
    test('未知取值收敛到 unknown，不拼出不存在的 key', () {
      expect(
          const OnlineDevice(deviceGroup: '', deviceType: 'watch').typeLabelKey,
          'device.type.unknown');
      expect(
          const OnlineDevice(deviceGroup: 'tv', deviceType: '').groupLabelKey,
          'device.group.unknown');
    });
  });

  /// 这些 key 是**动态拼**出来的（`device.type.$t`），i18n_parity_test 的字面量扫描看不见它们——
  /// 词条被删/拼错时没有任何测试会红，GetX 会静默把原始 key 显示到界面上。故在这里逐个兑现。
  group('动态 key 必须都有词条', () {
    final allKeys = <String>[
      for (final t in ['mac', 'win', 'linux', 'android', 'ios', 'web', 'watch'])
        OnlineDevice(deviceGroup: '', deviceType: t).typeLabelKey,
      for (final g in ['mobile', 'desktop', 'web', 'tv'])
        OnlineDevice(deviceGroup: g, deviceType: '').groupLabelKey,
    ];

    test('zh_CN 覆盖全部设备 key（含 unknown 兜底）', () {
      for (final key in allKeys) {
        expect(zhCN[key], isNotNull, reason: key);
      }
    });

    test('en_US 覆盖全部设备 key（含 unknown 兜底）', () {
      for (final key in allKeys) {
        expect(enUS[key], isNotNull, reason: key);
      }
    });
  });
}
