import 'dart:io';

import 'package:dio/dio.dart' as dio;
import 'package:dio/io.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../../config/app_config.dart';

/// 文件断点续传下载服务。
///
/// 语义对齐桌面端（lucky-client）的 Rust `media_download`：
/// - **幂等**：目标文件已存在 → 直接返回其路径，不重复下载；
/// - **断点续传**：进度写入持久的 `*.part`，重启/断网后按其大小发 `Range: bytes=N-` 从断点续传；
///   服务端不支持 Range（返回 200）时自动从头覆写；416（区间不可满足）视为已完整直接落地；
/// - **原子落地**：`*.part` 完成后 rename 到最终路径，杜绝崩溃留下半文件被误判为命中；
/// - **流式写入**：边下边写，大文件不整包驻留内存。
///
/// 下载走独立 dio（无鉴权/签名拦截器），可直连预签名/直链 URL；dev 放行自签证书。
class DownloadService extends GetxService {
  static DownloadService get to => Get.find();

  late final dio.Dio _dio = _buildDio();

  dio.Dio _buildDio() {
    final client = dio.Dio(dio.BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 10),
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

  /// 下载目录：`<app documents>/downloads`。
  Future<Directory> _downloadDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/downloads');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 断点续传下载 [url] 到设备，返回本地文件绝对路径。
  ///
  /// [fileName] 为落地文件名（会做非法字符净化）。[onProgress] 汇报 (已下载, 总量) 字节。
  Future<String> download(
    String url, {
    required String fileName,
    void Function(int received, int total)? onProgress,
    dio.CancelToken? cancelToken,
  }) async {
    final dir = await _downloadDir();
    final destPath = '${dir.path}/${_sanitize(fileName)}';
    final destFile = File(destPath);

    // 幂等：已存在直接返回
    if (await destFile.exists()) {
      return destPath;
    }

    final partFile = File('$destPath.part');
    var downloaded = await partFile.exists() ? await partFile.length() : 0;

    final headers = <String, String>{};
    if (downloaded > 0) {
      headers[HttpHeaders.rangeHeader] = 'bytes=$downloaded-';
    }

    final response = await _dio.get<dio.ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: dio.Options(
        responseType: dio.ResponseType.stream,
        headers: headers,
        // 手动判定 200/206/416，不让 dio 因 416 抛错
        validateStatus: (status) =>
            status != null && (status == 200 || status == 206 || status == 416),
      ),
    );

    final status = response.statusCode ?? 0;

    // 416：区间不可满足（.part 往往已是完整文件）→ 直接落地
    if (status == 416 && downloaded > 0) {
      await partFile.rename(destPath);
      return destPath;
    }

    // 206 且本地有进度 → 追加；否则（服务端 200 忽略 Range）从头覆写
    final append = status == 206 && downloaded > 0;
    if (!append) {
      downloaded = 0;
    }
    final total = _resolveTotal(response.headers, downloaded, append);
    onProgress?.call(downloaded, total);

    final sink =
        partFile.openWrite(mode: append ? FileMode.append : FileMode.write);
    try {
      await for (final chunk in response.data!.stream) {
        sink.add(chunk);
        downloaded += chunk.length;
        if (total > 0) onProgress?.call(downloaded, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    // 原子落地
    await partFile.rename(destPath);
    return destPath;
  }

  /// 由响应头推总量。Content-Length 是「剩余」字节：206 时总量 = 已下载 + 剩余。
  int _resolveTotal(dio.Headers headers, int downloaded, bool append) {
    final len =
        int.tryParse(headers.value(HttpHeaders.contentLengthHeader) ?? '') ?? 0;
    if (len <= 0) return 0;
    return append ? downloaded + len : len;
  }

  String _sanitize(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'download' : cleaned;
  }
}
