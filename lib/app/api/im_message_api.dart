import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_message_api.g.dart';

/// 消息发送、历史、撤回与离线补发。
@RestApi(baseUrl: '')
abstract class ImMessageApi {
  factory ImMessageApi(Dio dio, {String? baseUrl}) = _ImMessageApi;

  factory ImMessageApi.acquire() =>
      ImMessageApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('message'));

  @POST('/api/v1/message/single')
  Future<dynamic> sendSingle(@Body() Map<String, dynamic> body);

  @POST('/api/v1/message/group')
  Future<dynamic> sendGroup(@Body() Map<String, dynamic> body);

  @POST('/api/v1/message/recall')
  Future<dynamic> recall(@Body() Map<String, dynamic> body);

  @POST('/api/v1/message/single/list')
  Future<dynamic> singleHistory(@Body() Map<String, dynamic> body);

  @POST('/api/v1/message/group/list')
  Future<dynamic> groupHistory(@Body() Map<String, dynamic> body);

  @POST('/api/v1/message/offline/replay')
  Future<dynamic> replayOffline(@Query('deviceType') String deviceType);

  @POST('/api/v1/message/ack')
  Future<dynamic> acknowledge(@Body() Map<String, dynamic> body);

  @POST('/api/v1/message/media/video')
  Future<dynamic> sendVideo(@Body() Map<String, dynamic> body);
}
