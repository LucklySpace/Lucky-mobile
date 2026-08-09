import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_ai_api.g.dart';

@RestApi(baseUrl: '')
abstract class ImAiApi {
  factory ImAiApi(Dio dio, {String? baseUrl}) = _ImAiApi;

  factory ImAiApi.acquire() =>
      ImAiApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('ai'));

  @GET('/api/v1/ai/chat/ask')
  Future<dynamic> ask(@Query('text') String text);
}
