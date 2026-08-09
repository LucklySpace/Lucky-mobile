class ReleaseInfo {
  const ReleaseInfo({
    required this.appCode,
    required this.channel,
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.version,
    required this.buildNumber,
    required this.forceUpdate,
    required this.fullPackageRequired,
    this.minOsVersion,
    this.minAppVersion,
    this.notes,
    this.publishedAt,
    required this.asset,
  });

  final String appCode;
  final String channel;
  final String currentVersion;
  final int currentBuildNumber;
  final String version;
  final int buildNumber;
  final bool forceUpdate;
  final bool fullPackageRequired;
  final String? minOsVersion;
  final String? minAppVersion;
  final String? notes;
  final String? publishedAt;
  final ReleaseAsset asset;

  factory ReleaseInfo.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    return ReleaseInfo(
      appCode: json['appCode']?.toString() ?? '',
      channel: json['channel']?.toString() ?? 'stable',
      currentVersion: json['currentVersion']?.toString() ?? '',
      currentBuildNumber: _asInt(json['currentBuildNumber']),
      version: json['version']?.toString() ?? '',
      buildNumber: _asInt(json['buildNumber']),
      forceUpdate: json['forceUpdate'] == true,
      fullPackageRequired: json['fullPackageRequired'] == true,
      minOsVersion: json['minOsVersion']?.toString(),
      minAppVersion: json['minAppVersion']?.toString(),
      notes: json['notes']?.toString(),
      publishedAt: json['published_at']?.toString(),
      asset: ReleaseAsset.fromJson(json['asset']),
    );
  }

  static int _asInt(dynamic value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
}

class ReleaseAsset {
  const ReleaseAsset({
    required this.id,
    required this.name,
    required this.platform,
    required this.arch,
    this.variant,
    this.packageType,
    this.size,
    this.checksumType,
    this.checksum,
    required this.downloadUrl,
  });

  final String id;
  final String name;
  final String platform;
  final String arch;
  final String? variant;
  final String? packageType;
  final int? size;
  final String? checksumType;
  final String? checksum;
  final String downloadUrl;

  factory ReleaseAsset.fromJson(dynamic value) {
    final json = value is Map
        ? Map<String, dynamic>.from(value)
        : const <String, dynamic>{};
    final rawSize = json['size'];
    return ReleaseAsset(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      platform: json['platform']?.toString() ?? '',
      arch: json['arch']?.toString() ?? '',
      variant: json['variant']?.toString(),
      packageType: json['packageType']?.toString(),
      size: rawSize == null
          ? null
          : rawSize is num
              ? rawSize.toInt()
              : int.tryParse(rawSize.toString()),
      checksumType: json['checksumType']?.toString(),
      checksum: json['checksum']?.toString(),
      downloadUrl: json['downloadUrl']?.toString() ?? '',
    );
  }
}
