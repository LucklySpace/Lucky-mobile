import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_push_api.g.dart';

/// 离线推送设备接口。
///
/// 路径严格对齐 lucky-cloud `PushDeviceController`。不要把它放到 message 服务下，
/// 网关会把 `/push/**` 独立路由到 im-push。
@RestApi(baseUrl: '')
abstract class ImPushApi {
  factory ImPushApi(Dio dio, {String? baseUrl}) = _ImPushApi;

  factory ImPushApi.acquire() =>
      ImPushApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('push'));

  @POST('/api/v1/push/devices/register')
  Future<dynamic> register(@Body() Map<String, dynamic> body);

  @DELETE('/api/v1/push/devices/unregister')
  Future<dynamic> unregister(
    @Query('deviceId') String deviceId,
    @Query('channel') String? channel,
  );
}
