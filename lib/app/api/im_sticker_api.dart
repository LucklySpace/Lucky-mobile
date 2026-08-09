import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_sticker_api.g.dart';

/// 表情包、个人表情与收藏。
@RestApi(baseUrl: '')
abstract class ImStickerApi {
  factory ImStickerApi(Dio dio, {String? baseUrl}) = _ImStickerApi;

  factory ImStickerApi.acquire() =>
      ImStickerApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('business'));

  @GET('/api/v1/sticker/pack/list')
  Future<dynamic> packs();

  @GET('/api/v1/sticker/pack/{packId}/items')
  Future<dynamic> packItems(@Path('packId') String packId);

  @GET('/api/v1/sticker/favorite/list')
  Future<dynamic> favorites(@Query('userId') String userId);

  @GET('/api/v1/sticker/pack/collected')
  Future<dynamic> collectedPacks(@Query('userId') String userId);

  @POST('/api/v1/sticker/pack/{packId}/collect')
  Future<dynamic> collectPack(
    @Path('packId') String packId,
    @Query('userId') String userId,
  );

  @DELETE('/api/v1/sticker/pack/{packId}/collect')
  Future<dynamic> uncollectPack(
    @Path('packId') String packId,
    @Query('userId') String userId,
  );

  @POST('/api/v1/sticker/favorite')
  Future<dynamic> addFavorite(@Body() Map<String, dynamic> body);

  @DELETE('/api/v1/sticker/favorite/{id}')
  Future<dynamic> removeFavorite(
    @Path('id') String id,
    @Query('userId') String userId,
  );
}
