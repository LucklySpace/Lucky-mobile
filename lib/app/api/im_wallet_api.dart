import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'api_client_factory.dart';

part 'im_wallet_api.g.dart';

/// 钱包、交易记录与支付操作。
@RestApi(baseUrl: '')
abstract class ImWalletApi {
  factory ImWalletApi(Dio dio, {String? baseUrl}) = _ImWalletApi;

  factory ImWalletApi.acquire() =>
      ImWalletApi(ImApiFactory.dio, baseUrl: ImApiFactory.baseUrl('wallet'));

  @POST('/api/v1/wallet/create')
  Future<dynamic> create(@Body() Map<String, dynamic> body);

  @POST('/api/v1/wallet/user/{userId}/create')
  Future<dynamic> createForUser(@Path('userId') String userId);

  @GET('/api/v1/wallet/{address}')
  Future<dynamic> byAddress(@Path('address') String address);

  @GET('/api/v1/wallet/user/{userId}')
  Future<dynamic> byUser(@Path('userId') String userId);

  @GET('/api/v1/wallet/{address}/history')
  Future<dynamic> transactionsByAddress(
    @Path('address') String address,
    @Queries() Map<String, dynamic> queries,
  );

  @GET('/api/v1/wallet/user/{userId}/history')
  Future<dynamic> transactionsByUser(
    @Path('userId') String userId,
    @Queries() Map<String, dynamic> queries,
  );

  @GET('/api/v1/payment/fee')
  Future<dynamic> fee();

  @POST('/api/v1/payment/pay')
  Future<dynamic> pay(@Body() Map<String, dynamic> body);

  @POST('/api/v1/payment/transfer')
  Future<dynamic> transfer(@Body() Map<String, dynamic> body);

  @POST('/api/v1/payment/confirm')
  Future<dynamic> confirm(@Body() Map<String, dynamic> body);

  @POST('/api/v1/payment/return')
  Future<dynamic> returnPayment(@Body() Map<String, dynamic> body);

  @POST('/api/v1/payment/cancel')
  Future<dynamic> cancel(@Body() Map<String, dynamic> body);
}
