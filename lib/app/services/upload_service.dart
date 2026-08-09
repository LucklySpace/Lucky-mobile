import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' as dio;
import 'package:dio/io.dart';
import 'package:get/get.dart';

import '../../config/app_config.dart';
import '../../exceptions/app_exception.dart';
import '../api/api_service.dart';

/// 上传场景，决定命中 im-oss 的哪个端点（各端点有不同的类型白名单校验）
enum UploadScene {
  image,
  avatar,
  audio,
  file,
}

/// 上传结果：对应后端 `FileVo`
class UploadResult {
  final String identifier;
  final String path;
  final String? name;
  final int? size;
  final String? type;
  final String? thumbnailPath;

  const UploadResult({
    required this.identifier,
    required this.path,
    this.name,
    this.size,
    this.type,
    this.thumbnailPath,
  });

  factory UploadResult.fromJson(Map<String, dynamic> json) {
    return UploadResult(
      identifier: json['identifier']?.toString() ?? '',
      // 兼容早期字段名：后端 FileVo 用 path
      path: (json['path'] ?? json['url'] ?? json['key'] ?? '').toString(),
      name: json['name']?.toString(),
      size: json['size'] is int
          ? json['size'] as int
          : int.tryParse(json['size']?.toString() ?? ''),
      type: json['type']?.toString(),
      thumbnailPath: json['thumbnailPath']?.toString(),
    );
  }

  bool get isValid => path.isNotEmpty;
}

/// 文件上传服务。
///
/// **identifier 必须是文件内容的 md5**，这是与 im-oss 的硬约定：
/// 服务端把它当秒传去重键——命中就**原样返回已存在的那个文件、根本不上传新内容**。
/// 只有内容 md5 能让「同内容命中、异内容必不命中」这个语义成立。
///
/// **断点续传（大文件走分片直传）**：
/// 通用文件（[UploadScene.file]）超过一个分片时走 im-oss 分片流程——
/// `check`（查进度/秒传）→ `init`（拿每片预签名 PUT URL）或续传 `undoneChunkMap`（只补缺片）
/// → 分片**直传对象存储**（并发 + 逐片重试）→ `merge`（合并）。
/// 续传的**唯一权威**是后端 `check`：分片大小取固定常量 [_partSize]，`partNum`/`partSize`
/// 是「文件大小的纯函数」，进程被杀/断网后按同一常量重新切片即字节对齐，无需任何本地续传状态。
/// 图片/头像/音频仍走各自的单发媒体端点（体积小、且端点本就是单发设计）。
class UploadService extends GetxService {
  static UploadService get to => Get.find();

  ApiService get _api => Get.find<ApiService>();

  /// 分片大小（字节）。S3 分片下限 5MiB，取 8MiB 更稳；作为常量保证切片确定性。
  static const int _partSize = 8 * 1024 * 1024;

  /// 触发分片续传的阈值：大于一个分片才走分片（≤ 一片直接单发）。
  static const int _multipartThreshold = _partSize;

  /// 分片直传的并发度（每片 [_partSize] 会短暂驻留内存，移动端取小值）。
  static const int _maxConcurrency = 2;

  /// 单个分片的最大重试次数（网络抖动兜底）。
  static const int _maxPartRetry = 3;

  /// 直传对象存储用的裸 dio：无鉴权/签名拦截器、无 baseUrl，直连预签名 URL；
  /// dev 放行自签证书（与主 dio `_setupSSL` 同策略）。给足收发超时避免大分片被打断。
  late final dio.Dio _rawDio = _buildRawDio();

  dio.Dio _buildRawDio() {
    final client = dio.Dio(dio.BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(minutes: 5),
      receiveTimeout: const Duration(minutes: 5),
    ));
    if (AppConfig.isDebug) {
      (client.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final http = HttpClient();
        http.badCertificateCallback =
            (X509Certificate cert, String host, int port) => true;
        return http;
      };
    }
    return client;
  }

  /// 流式计算文件内容 md5（大文件不整体读进内存）
  static Future<String> computeIdentifier(File file) async {
    final digest = await md5.bind(file.openRead()).first;
    return digest.toString();
  }

  /// 上传文件并返回后端记录。失败抛 [BusinessException]。
  Future<UploadResult> upload(File file, {required UploadScene scene}) async {
    if (!await file.exists()) {
      throw BusinessException('文件不存在');
    }

    final identifier = await computeIdentifier(file);
    final size = await file.length();

    // 仅通用文件在超过一个分片时走断点续传；图片/头像/音频走各自单发媒体端点
    if (scene == UploadScene.file && size > _multipartThreshold) {
      return _resumableUpload(file, identifier, size);
    }
    return _singleShotUpload(file, identifier, scene);
  }

  /// 单发上传（含服务端 md5 秒传），语义与旧实现一致。
  Future<UploadResult> _singleShotUpload(
      File file, String identifier, UploadScene scene) async {
    final fileName = _fileName(file);
    final formData = dio.FormData.fromMap({
      'file': await dio.MultipartFile.fromFile(file.path, filename: fileName),
    });

    final response = switch (scene) {
      UploadScene.image => await _api.uploadImage(identifier, formData),
      UploadScene.avatar => await _api.uploadAvatar(identifier, formData),
      UploadScene.audio => await _api.uploadAudio(identifier, formData),
      UploadScene.file => await _api.uploadFile(identifier, formData),
    };

    if (!response.isSuccess || response.data == null) {
      throw BusinessException(
        response.message.isNotEmpty ? response.message : '文件上传失败',
        code: response.code,
      );
    }

    final result = UploadResult.fromJson(response.data!);
    if (!result.isValid) {
      throw BusinessException('文件上传失败：服务端未返回文件地址');
    }
    return result;
  }

  /// 分片断点续传上传。
  Future<UploadResult> _resumableUpload(
      File file, String identifier, int size) async {
    const partSize = _partSize;
    final partNum = max(1, (size / partSize).ceil());
    final fileName = _fileName(file);

    // 1. 查进度：续传/秒传的单一权威
    final checkResp = await _api.checkMultipartUpload(identifier);
    if (!checkResp.isSuccess || checkResp.data == null) {
      throw BusinessException(
        checkResp.message.isNotEmpty ? checkResp.message : '查询上传进度失败',
        code: checkResp.code,
      );
    }
    final progress = checkResp.data!;

    // 秒传：整文件已存在且扫描通过，直接返回地址
    if (_asInt(progress['isFinish']) == 1) {
      final path = (progress['path'] ?? '').toString();
      if (path.isEmpty) {
        throw BusinessException('秒传命中但服务端未返回文件地址');
      }
      return UploadResult(identifier: identifier, path: path, size: size);
    }

    Map<String, String> uploadUrls;
    if (_asInt(progress['isNew']) == 1) {
      // 全新：初始化分片，拿每片预签名 PUT URL
      final initResp = await _api.initMultipartUpload({
        'identifier': identifier,
        'fileName': fileName,
        'fileSize': size,
        'partSize': partSize,
        'partNum': partNum,
        'contentType': 'application/octet-stream',
      });
      if (!initResp.isSuccess || initResp.data == null) {
        throw BusinessException(
          initResp.message.isNotEmpty ? initResp.message : '分片初始化失败',
          code: initResp.code,
        );
      }
      uploadUrls = _stringMap(initResp.data!['uploadUrl']);
    } else {
      // 续传：只补 undoneChunkMap 里的缺片
      uploadUrls = _stringMap(progress['undoneChunkMap']);
    }

    // 2. 上传缺片（并发 + 逐片重试）
    await _uploadParts(file, uploadUrls, partSize, size);

    // 3. 合并（幂等：已完成按成功重放返回）
    final mergeResp = await _api.mergeMultipartUpload(identifier);
    if (!mergeResp.isSuccess || mergeResp.data == null) {
      throw BusinessException(
        mergeResp.message.isNotEmpty ? mergeResp.message : '分片合并失败',
        code: mergeResp.code,
      );
    }
    final result = UploadResult.fromJson(mergeResp.data!);
    if (!result.isValid) {
      throw BusinessException('文件上传失败：服务端未返回文件地址');
    }
    return result;
  }

  /// 并发上传给定分片集合（key=分片号，value=预签名 URL）。
  ///
  /// Dart 单线程事件循环下，`cursor++` 在 await 之前同步完成，多 worker 不会抢到同一分片。
  Future<void> _uploadParts(
      File file, Map<String, String> urls, int partSize, int total) async {
    final entries = urls.entries.toList();
    if (entries.isEmpty) return; // 缺片为空（全传完但未合并）→ 直接进入合并
    var cursor = 0;

    Future<void> worker() async {
      while (cursor < entries.length) {
        final entry = entries[cursor++];
        final partNo = int.parse(entry.key);
        final start = (partNo - 1) * partSize;
        final end = min(start + partSize, total);
        final bytes = await _readSlice(file, start, end);
        await _putPartWithRetry(entry.value, bytes);
      }
    }

    final parallel = min(_maxConcurrency, entries.length);
    await Future.wait(List.generate(parallel, (_) => worker()));
  }

  /// 读取文件字节区间 [start, end)（`openRead` 独立流，天然并发安全）。
  Future<Uint8List> _readSlice(File file, int start, int end) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.openRead(start, end)) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// 直传单个分片到预签名 PUT URL（绕过应用拦截器），带重试。
  Future<void> _putPartWithRetry(String url, Uint8List bytes) async {
    var attempt = 0;
    for (;;) {
      try {
        await _rawDio.put(
          url,
          data: Stream.fromIterable([bytes]),
          options: dio.Options(
            headers: {dio.Headers.contentLengthHeader: bytes.length},
            contentType: 'application/octet-stream',
          ),
        );
        return;
      } catch (e) {
        if (++attempt >= _maxPartRetry) {
          throw BusinessException('分片上传失败：$e');
        }
        await Future.delayed(Duration(milliseconds: 300 * attempt));
      }
    }
  }

  String _fileName(File file) =>
      file.uri.pathSegments.isNotEmpty ? file.uri.pathSegments.last : 'file';

  static int _asInt(dynamic value) =>
      value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;

  static Map<String, String> _stringMap(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    return {};
  }
}
