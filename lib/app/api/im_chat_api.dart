import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_chat_api.g.dart';

/// 会话列表、会话设置和已读状态。
@RestApi(baseUrl: '')
abstract class ImChatApi {
  factory ImChatApi(Dio dio, {String? baseUrl}) = _ImChatApi;

  factory ImChatApi.acquire() =>
      ImChatApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('business'));

  @POST('/api/v1/chat/list')
  Future<dynamic> chats(@Body() Map<String, dynamic> body);

  @GET('/api/v1/chat/one')
  Future<dynamic> chat(@Queries() Map<String, dynamic> queries);

  @POST('/api/v1/chat/read')
  Future<dynamic> read(@Body() Map<String, dynamic> body);

  @POST('/api/v1/chat/create')
  Future<dynamic> create(@Body() Map<String, dynamic> body);

  @POST('/api/v1/chat/update')
  Future<dynamic> update(@Body() Map<String, dynamic> body);

  @POST('/api/v1/chat/clear')
  Future<dynamic> clear(@Body() Map<String, dynamic> body);
}
