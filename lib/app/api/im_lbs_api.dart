import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_lbs_api.g.dart';

/// 定位、地图与实时位置共享接口。
///
/// 路径严格对齐 lucky-cloud `im-lbs`，供应商密钥始终留在服务端。
@RestApi(baseUrl: '')
abstract class ImLbsApi {
  factory ImLbsApi(Dio dio, {String? baseUrl}) = _ImLbsApi;

  factory ImLbsApi.acquire() =>
      ImLbsApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('lbs'));

  @GET('/api/v1/lbs/map/regeo')
  Future<dynamic> regeo(
    @Query('lat') double latitude,
    @Query('lng') double longitude,
  );

  @GET('/api/v1/lbs/map/poi/around')
  Future<dynamic> poiAround(
    @Query('lat') double latitude,
    @Query('lng') double longitude,
    @Query('keyword') String? keyword,
    @Query('pageSize') int pageSize,
  );

  @GET('/api/v1/lbs/map/poi/search')
  Future<dynamic> poiSearch(
    @Query('keyword') String keyword,
    @Query('city') String? city,
  );

  @POST('/api/v1/lbs/share/update')
  Future<dynamic> shareUpdate(@Body() Map<String, dynamic> body);

  @POST('/api/v1/lbs/share/leave')
  Future<dynamic> shareLeave(@Query('sessionId') String sessionId);

  @GET('/api/v1/lbs/share/members')
  Future<dynamic> shareMembers(@Query('sessionId') String sessionId);

  @POST('/api/v1/lbs/location')
  Future<dynamic> reportLocation(@Body() Map<String, dynamic> body);

  @POST('/api/v1/lbs/nearby')
  Future<dynamic> nearby(@Body() Map<String, dynamic> body);
}
