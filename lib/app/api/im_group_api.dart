import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_group_api.g.dart';

/// 群关系、成员和群管理。
@RestApi(baseUrl: '')
abstract class ImGroupApi {
  factory ImGroupApi(Dio dio, {String? baseUrl}) = _ImGroupApi;

  factory ImGroupApi.acquire() =>
      ImGroupApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('business'));

  @GET('/api/v1/relationship/groups/list')
  Future<dynamic> groups(@Queries() Map<String, dynamic> queries);

  @POST('/api/v1/group/member')
  Future<dynamic> members(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/approve')
  Future<dynamic> approve(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/quit')
  Future<dynamic> quit(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/create')
  Future<dynamic> create(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/invite')
  Future<dynamic> invite(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/invite/list')
  Future<dynamic> invites(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/info')
  Future<dynamic> info(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/update')
  Future<dynamic> update(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/member/kick')
  Future<dynamic> kickMember(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/member/setAdmin')
  Future<dynamic> setAdmin(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/transferOwner')
  Future<dynamic> transferOwner(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/member/mute')
  Future<dynamic> muteMember(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/muteAll')
  Future<dynamic> muteAll(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/dismiss')
  Future<dynamic> dismiss(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/announcement')
  Future<dynamic> setAnnouncement(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/setJoinMode')
  Future<dynamic> setJoinMode(@Body() Map<String, dynamic> body);

  @POST('/api/v1/group/member/update')
  Future<dynamic> updateMember(@Body() Map<String, dynamic> body);
}
