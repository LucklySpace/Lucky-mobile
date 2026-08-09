import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_file_api.g.dart';

/// 媒体上传与大文件分片续传。
@RestApi(baseUrl: '')
abstract class ImFileApi {
  factory ImFileApi(Dio dio, {String? baseUrl}) = _ImFileApi;

  factory ImFileApi.acquire() =>
      ImFileApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('oss'));

  @POST('/api/v1/media/image/upload')
  Future<dynamic> uploadImage(
    @Query('identifier') String identifier,
    @Body() FormData data,
  );

  @POST('/api/v1/media/avatar/upload')
  Future<dynamic> uploadAvatar(
    @Query('identifier') String identifier,
    @Body() FormData data,
  );

  @POST('/api/v1/media/audio/upload')
  Future<dynamic> uploadAudio(
    @Query('identifier') String identifier,
    @Body() FormData data,
  );

  @POST('/api/v1/file/upload')
  Future<dynamic> uploadFile(
    @Query('identifier') String identifier,
    @Body() FormData data,
  );

  @GET('/api/v1/file/multipart/check')
  Future<dynamic> checkMultipart(@Query('identifier') String identifier);

  @POST('/api/v1/file/multipart/init')
  Future<dynamic> initMultipart(@Body() Map<String, dynamic> body);

  @POST('/api/v1/file/multipart/merge')
  Future<dynamic> mergeMultipart(@Query('identifier') String identifier);
}
