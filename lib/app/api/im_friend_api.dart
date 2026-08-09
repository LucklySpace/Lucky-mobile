import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_friend_api.g.dart';

/// 好友关系、新好友申请与黑名单。
@RestApi(baseUrl: '')
abstract class ImFriendApi {
  factory ImFriendApi(Dio dio, {String? baseUrl}) = _ImFriendApi;

  factory ImFriendApi.acquire() =>
      ImFriendApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('business'));

  @GET('/api/v1/relationship/contacts/list')
  Future<dynamic> contacts(@Queries() Map<String, dynamic> queries);

  @GET('/api/v1/relationship/newFriends/list')
  Future<dynamic> requests(@Queries() Map<String, dynamic> queries);

  @POST('/api/v1/relationship/getFriendInfo')
  Future<dynamic> friendInfo(@Body() Map<String, dynamic> body);

  @POST('/api/v1/relationship/search/getFriendInfoList')
  Future<dynamic> search(@Body() Map<String, dynamic> body);

  @POST('/api/v1/relationship/requestContact')
  Future<dynamic> requestContact(@Body() Map<String, dynamic> body);

  @POST('/api/v1/relationship/approveContact')
  Future<dynamic> approveContact(@Body() Map<String, dynamic> body);

  @POST('/api/v1/relationship/deleteFriendById')
  Future<dynamic> deleteContact(@Body() Map<String, dynamic> body);

  @POST('/api/v1/relationship/updateFriendRemark')
  Future<dynamic> updateRemark(@Body() Map<String, dynamic> body);

  @GET('/api/v1/relationship/blacklist/list')
  Future<dynamic> blacklist(@Queries() Map<String, dynamic> queries);

  @POST('/api/v1/relationship/blockFriend')
  Future<dynamic> block(@Body() Map<String, dynamic> body);

  @POST('/api/v1/relationship/unblockFriend')
  Future<dynamic> unblock(@Body() Map<String, dynamic> body);
}
