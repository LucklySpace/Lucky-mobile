import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_platform_api.g.dart';

/// 平台能力接口。目前仅暴露聊天图片 OCR。
@RestApi(baseUrl: '')
abstract class ImPlatformApi {
  factory ImPlatformApi(Dio dio, {String? baseUrl}) = _ImPlatformApi;

  factory ImPlatformApi.acquire() => ImPlatformApi(
        ImApiFactory.dio,
        baseUrl: ImApiFactory.baseUrl('platform'),
      );

  @GET('/api/v1/ocr/url')
  Future<dynamic> recognizeImageUrl(@Query('url') String url);
}
