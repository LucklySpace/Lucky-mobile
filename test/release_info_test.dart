import 'package:flutter_im/app/models/release_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ReleaseInfo 兼容后端 Long 字符串并完整解析更新策略与资产', () {
    final release = ReleaseInfo.fromJson({
      'appCode': 'lucky-mobile',
      'channel': 'stable',
      'currentVersion': '1.0.0',
      'currentBuildNumber': 1,
      'version': '1.1.0',
      'buildNumber': '12',
      'forceUpdate': true,
      'fullPackageRequired': true,
      'minAppVersion': '1.0.5',
      'published_at': '2026-08-09T08:00:00Z',
      'asset': {
        'id': '9007199254740993',
        'name': 'lucky-mobile.apk',
        'platform': 'android',
        'arch': 'arm64-v8a',
        'packageType': 'apk',
        'size': '10485760',
        'checksumType': 'sha256',
        'checksum': 'abc',
        'downloadUrl': 'https://cdn.example/lucky-mobile.apk',
      },
    });

    expect(release.buildNumber, 12);
    expect(release.forceUpdate, isTrue);
    expect(release.fullPackageRequired, isTrue);
    expect(release.asset.id, '9007199254740993');
    expect(release.asset.size, 10485760);
    expect(release.asset.packageType, 'apk');
  });
}
