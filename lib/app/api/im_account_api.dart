import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_account_api.g.dart';

/// 当前账号的安全操作。身份只从网关鉴权信息取得，客户端不传可伪造的目标用户。
@RestApi(baseUrl: '')
abstract class ImAccountApi {
  factory ImAccountApi(Dio dio, {String? baseUrl}) = _ImAccountApi;

  factory ImAccountApi.acquire() =>
      ImAccountApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('auth'));

  @PUT('/api/v1/auth/password')
  Future<dynamic> changePassword(@Body() Map<String, dynamic> body);
}

@RestApi(baseUrl: '')
abstract class ImUserApi {
  factory ImUserApi(Dio dio, {String? baseUrl}) = _ImUserApi;

  factory ImUserApi.acquire() =>
      ImUserApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('business'));

  @DELETE('/api/v1/user/delete')
  Future<dynamic> deleteCurrentUser();

  @POST('/api/v1/user/update')
  Future<dynamic> update(@Body() Map<String, dynamic> body);
}
