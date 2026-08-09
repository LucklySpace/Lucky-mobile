import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_device_api.g.dart';

/// 当前账号的在线设备。
@RestApi(baseUrl: '')
abstract class ImDeviceApi {
  factory ImDeviceApi(Dio dio, {String? baseUrl}) = _ImDeviceApi;

  factory ImDeviceApi.acquire() =>
      ImDeviceApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('business'));

  @GET('/api/v1/device/list')
  Future<dynamic> devices(@Queries() Map<String, dynamic> queries);

  @POST('/api/v1/device/logout')
  Future<dynamic> logout(@Body() Map<String, dynamic> body);
}
