import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _channels = {
  'stable',
  'beta',
  'alpha',
  'canary',
  'nightly',
  'internal',
  'store',
};
const _targets = {'android-apk', 'android-aab', 'ios', 'all'};
final _versionPattern = RegExp(
  r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$',
);

Future<void> main(List<String> arguments) async {
  try {
    final options = _Options.parse(arguments);
    final root = Directory.current.absolute;
    final pubspec = File('${root.path}/pubspec.yaml');
    if (!pubspec.existsSync()) {
      throw const FormatException('请在 lucky-mobile 项目根目录执行打包脚本');
    }

    final pubspecVersion = _readPubspecVersion(pubspec.readAsStringSync());
    final version = options.version ?? pubspecVersion.$1;
    final buildNumber = options.buildNumber ?? pubspecVersion.$2;
    if (!_versionPattern.hasMatch(version)) {
      throw const FormatException('版本号必须是标准 SemVer，例如：1.2.3');
    }
    if (buildNumber <= 0) {
      throw const FormatException('build-number 必须是正整数');
    }

    final sourceEnv = File(
      _absolutePath(root.path, options.envFile ?? '.env.production'),
    );
    if (!sourceEnv.existsSync()) {
      throw FormatException(
        '生产环境文件不存在：${sourceEnv.path}；请从 .env.production.example 复制',
      );
    }
    var runtimeEnvContent = sourceEnv.readAsStringSync();
    final sourceValues = _parseEnv(runtimeEnvContent);
    final channel =
        (options.channel ?? sourceValues['RELEASE_CHANNEL'] ?? 'stable')
            .trim()
            .toLowerCase();
    if (!_channels.contains(channel)) {
      throw FormatException('不支持的发布渠道：$channel');
    }
    final variant = options.variant ?? sourceValues['RELEASE_VARIANT'] ?? '';
    runtimeEnvContent = _setEnv(runtimeEnvContent, 'RELEASE_CHANNEL', channel);
    runtimeEnvContent = _setEnv(runtimeEnvContent, 'RELEASE_VARIANT', variant);
    final runtimeValues = _parseEnv(runtimeEnvContent);
    _validateProductionEnv(runtimeValues);

    final needsAndroid = options.target != 'ios';
    final needsIos = options.target == 'ios' || options.target == 'all';
    final signing = needsAndroid ? _androidSigning(root.path) : null;
    if (!options.dryRun && needsAndroid && signing == null) {
      throw const FormatException(
        'Android 正式签名未配置：请提供 android/key.properties 或 ANDROID_KEYSTORE_* 环境变量',
      );
    }
    if (needsIos && !Platform.isMacOS) {
      throw const FormatException('iOS IPA 只能在 macOS 上构建');
    }

    final outputRoot = Directory(
      _absolutePath(root.path, options.output ?? 'release/lucky-mobile'),
    );
    final destination = Directory(
      '${outputRoot.path}/$version+$buildNumber/$channel',
    );
    final plan = <String, Object?>{
      'appCode': 'lucky-mobile',
      'target': options.target,
      'version': version,
      'buildNumber': buildNumber,
      'channel': channel,
      'variant': variant.isEmpty ? null : variant,
      'environmentFile': sourceEnv.path,
      'androidSigningConfigured': signing != null,
      'iosExportMethod': needsIos ? options.exportMethod : null,
      'splitPerAbi': options.splitPerAbi,
      'obfuscate': options.obfuscate,
      'output': destination.path,
    };
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(plan));
    if (options.dryRun) return;

    _safeReset(destination, outputRoot);
    if (!options.skipChecks) {
      await _run('flutter', ['pub', 'get'], root.path);
      await _run('flutter', ['analyze'], root.path);
    }

    final runtimeEnv = File('${root.path}/.env');
    final previousEnv =
        runtimeEnv.existsSync() ? runtimeEnv.readAsBytesSync() : null;
    try {
      runtimeEnv.writeAsStringSync(runtimeEnvContent);
      if (options.target == 'android-apk' || options.target == 'all') {
        await _buildAndroidApk(
            options, root.path, destination.path, version, buildNumber);
      }
      if (options.target == 'android-aab' || options.target == 'all') {
        await _buildAndroidAab(
            options, root.path, destination.path, version, buildNumber);
      }
      if (needsIos) {
        await _buildIos(
            options, root.path, destination.path, version, buildNumber);
      }
    } finally {
      if (previousEnv == null) {
        if (runtimeEnv.existsSync()) runtimeEnv.deleteSync();
      } else {
        runtimeEnv.writeAsBytesSync(previousEnv);
      }
    }

    final artifacts = await _collectArtifacts(
        options, root.path, destination, version, buildNumber, channel);
    if (artifacts.isEmpty) {
      throw const FileSystemException('构建成功但未找到可发布安装包');
    }
    final manifest = {
      ...plan,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'files': artifacts,
    };
    File('${destination.path}/release-manifest.json').writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(manifest)}\n');
    stdout.writeln('移动端发布产物已汇总：${destination.path}');
  } on FormatException catch (error) {
    stderr.writeln('[package-release] ${error.message}');
    exitCode = 64;
  } catch (error) {
    stderr.writeln('[package-release] $error');
    exitCode = 1;
  }
}

class _Options {
  const _Options({
    required this.target,
    this.envFile,
    this.version,
    this.buildNumber,
    this.channel,
    this.variant,
    this.output,
    this.exportMethod = 'app-store',
    this.splitPerAbi = false,
    this.obfuscate = false,
    this.skipChecks = false,
    this.dryRun = false,
  });

  final String target;
  final String? envFile;
  final String? version;
  final int? buildNumber;
  final String? channel;
  final String? variant;
  final String? output;
  final String exportMethod;
  final bool splitPerAbi;
  final bool obfuscate;
  final bool skipChecks;
  final bool dryRun;

  static _Options parse(List<String> arguments) {
    if (arguments.isEmpty || arguments.first.startsWith('--')) {
      throw const FormatException(
        '用法：scripts/package-release.sh <android-apk|android-aab|ios|all> [选项]',
      );
    }
    final target = arguments.first;
    if (!_targets.contains(target)) throw FormatException('不支持的构建目标：$target');
    final values = <String, String>{};
    final flags = <String>{};
    for (var index = 1; index < arguments.length; index++) {
      final argument = arguments[index];
      if (!argument.startsWith('--')) throw FormatException('不支持的参数：$argument');
      final separator = argument.indexOf('=');
      final key = argument.substring(2, separator < 0 ? null : separator);
      if ({'split-per-abi', 'obfuscate', 'skip-checks', 'dry-run'}
          .contains(key)) {
        if (separator >= 0) throw FormatException('--$key 不接受值');
        flags.add(key);
        continue;
      }
      final value = separator >= 0
          ? argument.substring(separator + 1)
          : (++index < arguments.length ? arguments[index] : '');
      if (value.isEmpty || value.startsWith('--')) {
        throw FormatException('--$key 缺少值');
      }
      if (!{
        'env',
        'version',
        'build-number',
        'channel',
        'variant',
        'output',
        'export-method'
      }.contains(key)) {
        throw FormatException('不支持的参数：--$key');
      }
      values[key] = value;
    }
    const exportMethods = {'app-store', 'ad-hoc', 'development', 'enterprise'};
    final exportMethod = values['export-method'] ?? 'app-store';
    if (!exportMethods.contains(exportMethod)) {
      throw FormatException('不支持的 iOS export-method：$exportMethod');
    }
    final buildNumber = values['build-number'] == null
        ? null
        : int.tryParse(values['build-number']!);
    if (values['build-number'] != null && buildNumber == null) {
      throw const FormatException('build-number 必须是整数');
    }
    return _Options(
      target: target,
      envFile: values['env'],
      version: values['version'],
      buildNumber: buildNumber,
      channel: values['channel'],
      variant: values['variant'],
      output: values['output'],
      exportMethod: exportMethod,
      splitPerAbi: flags.contains('split-per-abi'),
      obfuscate: flags.contains('obfuscate'),
      skipChecks: flags.contains('skip-checks'),
      dryRun: flags.contains('dry-run'),
    );
  }
}

(String, int) _readPubspecVersion(String pubspec) {
  final matched = RegExp(r'^version:\s*([^\s+]+)\+(\d+)', multiLine: true)
      .firstMatch(pubspec);
  if (matched == null) {
    throw const FormatException('pubspec.yaml 缺少 version: x.y.z+build');
  }
  return (matched.group(1)!, int.parse(matched.group(2)!));
}

Map<String, String> _parseEnv(String content) {
  final values = <String, String>{};
  for (final rawLine in const LineSplitter().convert(content)) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final separator = line.indexOf('=');
    if (separator <= 0) continue;
    final key = line.substring(0, separator).trim();
    var value = line.substring(separator + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    values[key] = value;
  }
  return values;
}

String _setEnv(String content, String key, String value) {
  final lines = const LineSplitter().convert(content).toList();
  final pattern = RegExp('^${RegExp.escape(key)}\\s*=');
  final index = lines.indexWhere((line) => pattern.hasMatch(line.trimLeft()));
  final replacement = '$key=$value';
  if (index >= 0) {
    lines[index] = replacement;
  } else {
    lines.add(replacement);
  }
  return '${lines.join('\n')}\n';
}

void _validateProductionEnv(Map<String, String> values) {
  final environment = values['ENVIRONMENT']?.toLowerCase();
  if (environment != 'prod' && environment != 'production') {
    throw const FormatException('ENVIRONMENT 必须是 prod 或 production');
  }
  if (values['USE_HTTPS']?.toLowerCase() != 'true') {
    throw const FormatException('生产环境 USE_HTTPS 必须为 true');
  }
  for (final key in ['API_HOST', 'WS_HOST']) {
    final host = values[key]?.trim().toLowerCase() ?? '';
    if (host.isEmpty || host.contains('://')) {
      throw FormatException('$key 必须是纯主机名，不能包含协议');
    }
    if (host == 'auto' ||
        host == 'localhost' ||
        host == '0.0.0.0' ||
        host == '::1' ||
        host.startsWith('127.')) {
      throw FormatException('生产环境 $key 不能指向本机地址');
    }
  }
  for (final key in ['API_PORT', 'WS_PORT']) {
    final port = int.tryParse(values[key] ?? '');
    if (port == null || port <= 0 || port > 65535) {
      throw FormatException('$key 必须是有效端口');
    }
  }
}

Map<String, String>? _androidSigning(String root) {
  final properties = _parseProperties(File('$root/android/key.properties'));
  String value(String environmentKey, String propertyKey) =>
      Platform.environment[environmentKey]?.trim().isNotEmpty == true
          ? Platform.environment[environmentKey]!.trim()
          : properties[propertyKey]?.trim() ?? '';
  final signing = {
    'storeFile': value('ANDROID_KEYSTORE_PATH', 'storeFile'),
    'storePassword': value('ANDROID_KEYSTORE_PASSWORD', 'storePassword'),
    'keyAlias': value('ANDROID_KEY_ALIAS', 'keyAlias'),
    'keyPassword': value('ANDROID_KEY_PASSWORD', 'keyPassword'),
  };
  if (signing.values.any((item) => item.isEmpty)) return null;
  final configuredStore = signing['storeFile']!;
  final store = File(
    _absolutePath('$root/android', configuredStore),
  );
  if (!store.existsSync()) {
    throw FormatException('Android keystore 不存在：${store.path}');
  }
  return signing;
}

Map<String, String> _parseProperties(File file) {
  if (!file.existsSync()) return {};
  final values = <String, String>{};
  for (final rawLine in file.readAsLinesSync()) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final separator = line.indexOf('=');
    if (separator > 0) {
      values[line.substring(0, separator).trim()] =
          line.substring(separator + 1).trim();
    }
  }
  return values;
}

Future<void> _buildAndroidApk(
  _Options options,
  String root,
  String destination,
  String version,
  int buildNumber,
) async {
  final args = [
    'build',
    'apk',
    '--release',
    '--no-tree-shake-icons',
    '--build-name=$version',
    '--build-number=$buildNumber'
  ];
  if (options.splitPerAbi) args.add('--split-per-abi');
  _addObfuscationArgs(args, options, '$destination/symbols/android');
  await _run('flutter', args, root);
}

Future<void> _buildAndroidAab(
  _Options options,
  String root,
  String destination,
  String version,
  int buildNumber,
) async {
  final args = [
    'build',
    'appbundle',
    '--release',
    '--no-tree-shake-icons',
    '--build-name=$version',
    '--build-number=$buildNumber'
  ];
  _addObfuscationArgs(args, options, '$destination/symbols/android');
  await _run('flutter', args, root);
}

Future<void> _buildIos(
  _Options options,
  String root,
  String destination,
  String version,
  int buildNumber,
) async {
  final args = [
    'build',
    'ipa',
    '--release',
    '--no-tree-shake-icons',
    '--build-name=$version',
    '--build-number=$buildNumber',
    '--export-method=${options.exportMethod}',
  ];
  _addObfuscationArgs(args, options, '$destination/symbols/ios');
  await _run('flutter', args, root);
}

void _addObfuscationArgs(List<String> args, _Options options, String symbols) {
  if (!options.obfuscate) return;
  Directory(symbols).createSync(recursive: true);
  args.addAll(['--obfuscate', '--split-debug-info=$symbols']);
}

Future<List<Map<String, Object>>> _collectArtifacts(
  _Options options,
  String root,
  Directory destination,
  String version,
  int buildNumber,
  String channel,
) async {
  final sources = <File>[];
  if (options.target == 'android-apk' || options.target == 'all') {
    final directory = Directory('$root/build/app/outputs/flutter-apk');
    if (directory.existsSync()) {
      sources.addAll(directory.listSync().whereType<File>().where((file) =>
          options.splitPerAbi
              ? RegExp(r'app-(?:armeabi-v7a|arm64-v8a|x86_64)-release\.apk$')
                  .hasMatch(file.path)
              : file.uri.pathSegments.last == 'app-release.apk'));
    }
  }
  if (options.target == 'android-aab' || options.target == 'all') {
    final file = File('$root/build/app/outputs/bundle/release/app-release.aab');
    if (file.existsSync()) sources.add(file);
  }
  if (options.target == 'ios' || options.target == 'all') {
    final directory = Directory('$root/build/ios/ipa');
    if (directory.existsSync()) {
      final ipaFiles = directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.ipa'))
          .toList()
        ..sort((left, right) =>
            right.lastModifiedSync().compareTo(left.lastModifiedSync()));
      if (ipaFiles.isNotEmpty) sources.add(ipaFiles.first);
    }
  }
  final artifacts = <Map<String, Object>>[];
  for (final source in sources) {
    final originalName = source.uri.pathSegments.last;
    final name =
        'lucky-mobile_$version+${buildNumber}_${channel}_$originalName';
    final target = File('${destination.path}/$name');
    source.copySync(target.path);
    final digest = await sha256.bind(target.openRead()).first;
    artifacts.add({
      'name': name,
      'source': source.path,
      'size': target.lengthSync(),
      'sha256': digest.toString(),
    });
  }
  return artifacts;
}

Future<void> _run(
    String executable, List<String> arguments, String workingDirectory) async {
  stdout.writeln('> $executable ${arguments.join(' ')}');
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    mode: ProcessStartMode.inheritStdio,
  );
  final status = await process.exitCode;
  if (status != 0) {
    throw ProcessException(executable, arguments, '命令执行失败', status);
  }
}

void _safeReset(Directory directory, Directory outputRoot) {
  final root = outputRoot.absolute.path;
  final target = directory.absolute.path;
  final filesystemRoot = Directory(root).parent.absolute.path;
  final projectRoot = Directory.current.absolute.path;
  final userHome = Platform.environment['HOME'] == null
      ? null
      : Directory(Platform.environment['HOME']!).absolute.path;
  if (root == filesystemRoot || root == projectRoot || root == userHome) {
    throw FileSystemException('拒绝使用过宽的产物根目录', root);
  }
  if (target == root || !target.startsWith('$root${Platform.pathSeparator}')) {
    throw FileSystemException('拒绝清理不安全的产物目录', target);
  }
  final remainder = target.substring(root.length + 1);
  if (remainder.split(Platform.pathSeparator).length < 2) {
    throw FileSystemException('产物目录层级不足，拒绝清理', target);
  }
  if (directory.existsSync()) directory.deleteSync(recursive: true);
  directory.createSync(recursive: true);
}

String _absolutePath(String base, String path) {
  final isAbsolute = path.startsWith(Platform.pathSeparator) ||
      RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
  return isAbsolute
      ? File(path).absolute.path
      : File('$base/$path').absolute.path;
}
