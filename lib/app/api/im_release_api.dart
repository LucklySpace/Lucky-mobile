import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_release_api.g.dart';

/// 客户端公开 Release API。写操作仍只存在于云端后台管理接口。
@RestApi(baseUrl: '')
abstract class ImReleaseApi {
  factory ImReleaseApi(Dio dio, {String? baseUrl}) = _ImReleaseApi;

  factory ImReleaseApi.acquire() => ImReleaseApi(
        ImApiFactory.dio,
        baseUrl: ImApiFactory.baseUrl('system'),
      );

  @GET('/api/v1/releases/{appCode}/latest')
  Future<dynamic> latest(
    @Path('appCode') String appCode,
    @Query('currentVersion') String currentVersion,
    @Query('currentBuildNumber') int currentBuildNumber,
    @Query('platform') String platform,
    @Query('arch') String? arch,
    @Query('packageType') String? packageType,
    @Query('variant') String? variant,
    @Query('channel') String channel,
    @Header('X-Release-Device-Id') String deviceId,
  );
}
