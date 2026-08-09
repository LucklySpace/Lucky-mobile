import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_auth_api.g.dart';

/// 认证、令牌、验证码、二维码与当前用户查询。
@RestApi(baseUrl: '')
abstract class ImAuthApi {
  factory ImAuthApi(Dio dio, {String? baseUrl}) = _ImAuthApi;

  factory ImAuthApi.acquire() =>
      ImAuthApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('auth'));

  @POST('/api/v1/auth/login')
  Future<dynamic> login(@Body() Map<String, dynamic> body);

  @POST('/api/v1/auth/login/verify/sms')
  Future<dynamic> sendLoginVerifySms(@Body() Map<String, dynamic> body);

  @POST('/api/v1/auth/login/verify')
  Future<dynamic> verifyLogin(@Body() Map<String, dynamic> body);

  @GET('/api/v1/auth/logout')
  Future<dynamic> logout();

  @Extra({'skipAuth': true})
  @GET('/api/v1/auth/refresh/token')
  Future<dynamic> refreshToken(
    @Query('refreshToken') String refreshToken,
    @Header('X-Refresh-Token') String refreshTokenHeader,
  );

  @GET('/api/v1/auth/slider/challenge')
  Future<dynamic> sliderChallenge(@Query('phone') String phone);

  @GET('/api/v1/auth/sms')
  Future<dynamic> sendSms(@Queries() Map<String, dynamic> queries);

  @GET('/api/v1/auth/qrcode')
  Future<dynamic> qrcode(@Queries() Map<String, dynamic> queries);

  @POST('/api/v1/auth/qrcode/scan')
  Future<dynamic> scanQrcode(@Body() Map<String, dynamic> body);

  @GET('/api/v1/auth/qrcode/status')
  Future<dynamic> qrcodeStatus(@Queries() Map<String, dynamic> queries);

  @GET('/api/v1/auth/publickey')
  Future<dynamic> publicKey();

  @GET('/api/v1/auth/online')
  Future<dynamic> onlineStatus(@Queries() Map<String, dynamic> queries);

  @GET('/api/v1/auth/info')
  Future<dynamic> userInfo(@Queries() Map<String, dynamic> queries);
}
