import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_translation_api.g.dart';

@RestApi(baseUrl: '')
abstract class ImTranslationApi {
  factory ImTranslationApi(Dio dio, {String? baseUrl}) = _ImTranslationApi;

  factory ImTranslationApi.acquire() => ImTranslationApi(
        ImApiFactory.dio,
        baseUrl: ImApiFactory.baseUrl('translation'),
      );

  @POST('/api/v1/translations/translate')
  Future<dynamic> translate(@Body() Map<String, dynamic> body);
}
