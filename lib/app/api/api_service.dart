import 'package:dio/dio.dart' as dio;
import 'package:flutter/foundation.dart';
import 'package:flutter_im/app/controller/user_controller.dart';
import 'package:flutter_im/app/models/models.dart';
import 'package:flutter_im/constants/app_message.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;
import 'package:get/get.dart';

import '../../config/app_config.dart';
import '../../exceptions/app_exception.dart';
import '../../utils/api_response.dart';
import '../../utils/api_signer.dart';
import '../../utils/http.dart';
import '../../utils/slider_captcha.dart';

class ApiService extends GetxService {
  static ApiService get to => Get.find();

  late final Http _http;

  String? get _token => Get.find<UserController>().token.value;

  @override
  void onInit() {
    super.onInit();
    _initHttp();
  }

  void _initHttp() {
    _http = Http();
    _http.init(HttpConfig(
      baseUrl: AppConfig.apiServer,
      serviceBaseUrls: AppConfig.serviceUrls,
      dynamicHeaderBuilder: () async {
        final headers = <String, String>{
          // 网关 GatewayAuthFilter 的防重放：对**非 GET** 请求强制要求 X-Nonce + X-Timestamp
          // 两个请求头，缺失直接 400 MISSING_NONCE_TIMESTAMP。
          // 会话列表 / 消息历史 / 好友详情等全是 POST——此前一个都没带，所以整条业务链路被网关打回，
          // 表现就是「登录进去了但会话/消息同步不过来」。对所有请求统一附带（GET 侧网关会跳过校验，无副作用）。
          'X-Nonce': ApiSigner.generateNonce(),
          'X-Timestamp': ApiSigner.getTimestamp(),
        };
        final token = _token;
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Bearer $token';
        }
        return headers;
      },
      onGlobalError: (message) {
        debugPrint('API: $message');
      },
      // 401 → 用 refreshToken 换新令牌，成功后由 Http 自动重放原请求。
      // 此前这里是空的（http.dart 里只留了一句「预留：401 等全局业务拦截」），
      // 结果是访问令牌一过期，所有 HTTP 请求就静默全挂——WS 推的 103 也救不了，
      // 因为那时 WS 连接本身也已经因令牌失效断掉了。
      onUnauthorized: () => Get.find<UserController>().refreshAccessToken(),
      onAuthExpired: () => Get.find<UserController>().logout(),
      enableLogging: AppConfig.isDebug,
    ));

    if (AppConfig.apiSigningEnabled) {
      _http.addRequestInterceptor((options) async {
        final body = options.data;
        final bizParams = body is Map<String, dynamic>
            ? Map<String, dynamic>.from(body)
            : body is Map
                ? Map<String, dynamic>.from(body)
                : <String, dynamic>{};
        final signed = ApiSigner.buildSignedParams(
          bizParams,
          AppConfig.appId,
          AppConfig.appSecret,
        );
        options.queryParameters = {
          ...options.queryParameters,
          ...signed,
        };
        return options;
      });
    }
  }

  // ========================================
  // 认证相关 API (Gateway: /auth/** → im-auth)
  // 路径对齐 lucky-client 与 im-auth security ignore: /api/v1/auth/**
  // ========================================

  static const _authPrefix = '/api/v1/auth';

  Future<Result<LoginResponse>> login(Map<String, dynamic> data) {
    return _http.post<LoginResponse>(
      '$_authPrefix/login',
      service: 'auth',
      data: data,
      fromJson: (json) => LoginResponse.fromJson(json),
    );
  }

  Future<Result<dynamic>> logout() {
    return _http.get('$_authPrefix/logout', service: 'auth');
  }

  Future<Result<LoginResponse>> refreshToken(String refreshTokenValue) {
    return _http.get<LoginResponse>(
      '$_authPrefix/refresh/token',
      service: 'auth',
      params: {'refreshToken': refreshTokenValue},
      options: dio.Options(
        headers: {'X-Refresh-Token': refreshTokenValue},
        extra: const {'skipAuth': true},
      ),
      fromJson: (json) => LoginResponse.fromJson(json),
    );
  }

  /// 签发滑动验证码 challenge（发送短信验证码的前置步骤）。
  ///
  /// 服务端把 challenge 绑定到 手机号 + 客户端 IP + 设备 ID 上，一次性消费。
  /// 设备 ID 未显式传头时由服务端按 `User-Agent + IP` 摘要推导（见 RequestContextUtil），
  /// 因此本接口与随后的 [sendSms] 必须来自同一客户端、且都不带 `X-Device-Id`，否则校验不通过。
  Future<Result<SliderCaptchaChallenge>> getSliderCaptchaChallenge(String phone) {
    return _http.get<SliderCaptchaChallenge>(
      '$_authPrefix/slider/challenge',
      service: 'auth',
      params: {'phone': phone},
      fromJson: (json) => SliderCaptchaChallenge.fromJson(json),
    );
  }

  /// 发送登录短信验证码。
  ///
  /// 后端 `SmsSendQueryDto` 要求手机号 + 完整的滑动验证码证明（challengeId / token /
  /// 滑动耗时 / 距离 / 轨迹 / 轨迹签名），任一缺失即 400。参数由 [SliderCaptchaSolution] 构造。
  Future<Result<dynamic>> sendSms({
    required String phone,
    required SliderCaptchaSolution captcha,
  }) {
    return _http.get(
      '$_authPrefix/sms',
      service: 'auth',
      params: {
        'phone': phone,
        ...captcha.toQueryParams(),
      },
    );
  }

  Future<Result<QRCodeResponse>> getQRCode(Map<String, dynamic> params) {
    return _http.get<QRCodeResponse>(
      '$_authPrefix/qrcode',
      service: 'auth',
      params: params,
      fromJson: (json) => QRCodeResponse.fromJson(json),
    );
  }

  Future<Result<QRCodeStatusResponse>> scanQRCode(Map<String, dynamic> data) {
    return _http.post<QRCodeStatusResponse>(
      '$_authPrefix/qrcode/scan',
      service: 'auth',
      data: data,
      fromJson: (json) => QRCodeStatusResponse.fromJson(json),
    );
  }

  Future<Result<QRCodeStatusResponse>> checkQRCodeStatus(
      Map<String, dynamic> params) {
    return _http.get<QRCodeStatusResponse>(
      '$_authPrefix/qrcode/status',
      service: 'auth',
      params: params,
      fromJson: (json) => QRCodeStatusResponse.fromJson(json),
    );
  }

  Future<Result<Map<String, dynamic>>> getPublicKey() {
    return _http.get<Map<String, dynamic>>('$_authPrefix/publickey',
        service: 'auth');
  }

  Future<Result<dynamic>> getOnlineStatus(Map<String, dynamic> params) {
    return _http.get('$_authPrefix/online', service: 'auth', params: params);
  }

  Future<Result<User>> getUserInfo(Map<String, dynamic> params) {
    return _http.get<User>(
      '$_authPrefix/info',
      service: 'auth',
      params: params,
      fromJson: (json) => User.fromJson(json),
    );
  }

  // ========================================
  // 用户 / 好友相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<bool>> updateUserInfo(Map<String, dynamic> data) {
    return _http.post<bool>(
      '/api/v1/user/update',
      service: 'business',
      data: data,
      fromJson: (json) {
        if (json is Map<String, dynamic>) {
          return json['success'] == true;
        }
        return true;
      },
    );
  }

  Future<Result<List<Friend>>> getFriendList(Map<String, dynamic> params) {
    return _http.get<List<Friend>>('/api/v1/relationship/contacts/list',
        service: 'business',
        params: params,
        fromJson: (json) =>
            ApiResponse.parseList(json, Friend.fromJson));
  }

  Future<Result<List<Group>>> getGroupList(Map<String, dynamic> params) {
    return _http.get<List<Group>>('/api/v1/relationship/groups/list',
        service: 'business',
        params: params,
        fromJson: (json) =>
            ApiResponse.parseList(json, Group.fromJson));
  }

  Future<Result<List<FriendRequest>>> getRequestFriendList(
      Map<String, dynamic> params) {
    return _http.get<List<FriendRequest>>('/api/v1/relationship/newFriends/list',
        service: 'business',
        params: params,
        fromJson: (json) =>
            ApiResponse.parseList(json, FriendRequest.fromJson));
  }

  Future<Result<Friend>> getFriendInfo(Map<String, dynamic> data) {
    return _http.post<Friend>(
      '/api/v1/relationship/getFriendInfo',
      service: 'business',
      data: data,
      fromJson: (json) => Friend.fromJson(json),
    );
  }

  Future<Result<List<Friend>>> searchFriendInfoList(Map<String, dynamic> data) {
    return _http.post<List<Friend>>(
      '/api/v1/relationship/search/getFriendInfoList',
      service: 'business',
      data: data,
      fromJson: (json) =>
          ApiResponse.parseList(json, Friend.fromJson),
    );
  }

  Future<Result<dynamic>> requestContact(Map<String, dynamic> data) {
    return _http.post('/api/v1/relationship/requestContact',
        service: 'business', data: data);
  }

  Future<Result<dynamic>> approveContact(Map<String, dynamic> data) {
    return _http.post('/api/v1/relationship/approveContact',
        service: 'business', data: data);
  }

  Future<Result<dynamic>> deleteContact(Map<String, dynamic> data) {
    return _http.post('/api/v1/relationship/deleteFriendById',
        service: 'business', data: data);
  }

  Future<Result<dynamic>> updateFriendRemark(Map<String, dynamic> data) {
    return _http.post('/api/v1/relationship/updateFriendRemark',
        service: 'business', data: data);
  }

  /// 黑名单列表（仅自己可见；不含已到期的临时拉黑）
  Future<Result<List<Friend>>> getBlacklist(Map<String, dynamic> params) {
    return _http.get<List<Friend>>('/api/v1/relationship/blacklist/list',
        service: 'business',
        params: params,
        fromJson: (json) => ApiResponse.parseList(json, Friend.fromJson));
  }

  /// 拉黑（单向：对方无感知）
  Future<Result<dynamic>> blockFriend(Map<String, dynamic> data) {
    return _http.post('/api/v1/relationship/blockFriend',
        service: 'business', data: data);
  }

  /// 解除拉黑
  Future<Result<dynamic>> unblockFriend(Map<String, dynamic> data) {
    return _http.post('/api/v1/relationship/unblockFriend',
        service: 'business', data: data);
  }

  // ========================================
  // 群组相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<Map<String, GroupMember>>> getGroupMembers(
      Map<String, dynamic> data) {
    return _http.post<Map<String, GroupMember>>('/api/v1/group/member',
        service: 'business', data: data,
        fromJson: GroupMember.parseMembersResponse);
  }

  Future<Result<dynamic>> approveGroup(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/approve', service: 'business', data: data);
  }

  Future<Result<dynamic>> quitGroup(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/quit', service: 'business', data: data);
  }

  /// 创建群聊
  Future<Result<dynamic>> createGroup(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/create', service: 'business', data: data);
  }

  /// 邀请用户加入已有群聊
  Future<Result<dynamic>> inviteGroupMembers(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/invite', service: 'business', data: data);
  }

  Future<Result<List<GroupInviteRequest>>> getGroupInviteList(
      Map<String, dynamic> data) {
    return _http.post<List<GroupInviteRequest>>(
      '/api/v1/group/invite/list',
      service: 'business',
      data: data,
      fromJson: (json) =>
          ApiResponse.parseList(json, GroupInviteRequest.fromJson),
    );
  }

  Future<Result<Group>> getGroupInfo(Map<String, dynamic> data) {
    return _http.post<Group>(
      '/api/v1/group/info',
      service: 'business',
      data: data,
      fromJson: (json) => Group.fromJson(json),
    );
  }

  Future<Result<dynamic>> updateGroupInfo(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/update', service: 'business', data: data);
  }

  Future<Result<dynamic>> kickGroupMember(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/member/kick', service: 'business', data: data);
  }

  Future<Result<dynamic>> setGroupAdmin(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/member/setAdmin', service: 'business', data: data);
  }

  Future<Result<dynamic>> transferGroupOwner(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/transferOwner', service: 'business', data: data);
  }

  Future<Result<dynamic>> muteGroupMember(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/member/mute', service: 'business', data: data);
  }

  Future<Result<dynamic>> muteGroupAll(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/muteAll', service: 'business', data: data);
  }

  Future<Result<dynamic>> dismissGroup(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/dismiss', service: 'business', data: data);
  }

  Future<Result<dynamic>> setGroupAnnouncement(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/announcement', service: 'business', data: data);
  }

  Future<Result<dynamic>> setGroupJoinMode(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/setJoinMode', service: 'business', data: data);
  }

  Future<Result<dynamic>> updateGroupMember(Map<String, dynamic> data) {
    return _http.post('/api/v1/group/member/update', service: 'business', data: data);
  }

  // ========================================
  // 会话相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<List<Chats>>> getChatList(Map<String, dynamic> data) {
    return _http.post<List<Chats>>('/api/v1/chat/list',
        service: 'business',
        data: _normalizeChatCommand(data),
        fromJson: (json) =>
            ApiResponse.parseList(json, Chats.fromJson));
  }

  Future<Result<Chats>> getChat(Map<String, dynamic> params) {
    return _http.get<Chats>(
      '/api/v1/chat/one',
      service: 'business',
      params: _normalizeChatCommand(params),
      fromJson: (json) => Chats.fromJson(_unwrapChatSession(json)),
    );
  }

  Future<Result<dynamic>> readChat(Map<String, dynamic> data) {
    return _http.post('/api/v1/chat/read',
        service: 'business', data: _normalizeChatCommand(data));
  }

  Future<Result<Chats>> createChat(Map<String, dynamic> data) {
    return _http.post<Chats>('/api/v1/chat/create',
        service: 'business',
        data: _normalizeChatCommand(data),
        fromJson: (json) {
          final chat = Chats.fromJson(_unwrapChatSession(json));
          if (chat.chatId.isEmpty) {
            throw const FormatException('服务端返回的会话缺少 chatId');
          }
          return chat;
        });
  }

  /// 更新会话设置（置顶、免打扰），与后端 POST /api/v1/chat/update 对齐
  Future<Result<Chats>> updateChatSettings(Map<String, dynamic> data) {
    return _http.post<Chats>(
      '/api/v1/chat/update',
      service: 'business',
      data: _normalizeChatCommand(data),
      fromJson: (json) => Chats.fromJson(_unwrapChatSession(json)),
    );
  }

  /// 清空会话未读并推进已读游标（用户侧清空，不删服务端消息存档）
  Future<Result<void>> clearChatHistory(Map<String, dynamic> data) {
    return _http.post<void>(
      '/api/v1/chat/clear',
      service: 'business',
      data: _normalizeChatCommand(data),
    );
  }

  /// 会话命令的 ID 收口：后端 Chat*Dto 的会话主体字段一律叫 `ownerId`（非 `fromId`），
  /// 且 ownerId / toId / sessionId / sequence 均为 Long。与 lucky-client
  /// `utils/chatCommand.ts` 的 NUMERIC_KEYS 同一口径。
  static const _chatNumericKeys = ['ownerId', 'toId', 'sessionId', 'sequence'];

  static Map<String, dynamic> _normalizeChatCommand(Map<String, dynamic> data) {
    final payload = Map<String, dynamic>.from(data);
    for (final key in _chatNumericKeys) {
      final value = payload[key];
      if (value == null) continue;
      payload[key] = int.tryParse(value.toString()) ?? value;
    }
    return payload;
  }

  /// 消息历史查询收口：后端 `MessageHistoryQueryDto` 的 chatType / sessionId / userId
  /// 都是 `@NotNull(groups = Query)` 必填——userId 用于会话参与者鉴权（防 IDOR），漏传直接 400。
  /// 与 lucky-client `utils/messageCommand.ts#normalizeMessageHistoryQuery` 同一口径。
  static Map<String, dynamic> _normalizeMessageHistoryQuery(
      Map<String, dynamic> data) {
    final payload = Map<String, dynamic>.from(data);
    for (final key in ['sessionId', 'userId', 'minSequence']) {
      final value = payload[key];
      if (value == null) continue;
      payload[key] = int.tryParse(value.toString()) ?? value;
    }
    return payload;
  }

  static Map<String, dynamic> _unwrapChatSession(dynamic json) {
    if (json is Map) {
      return Map<String, dynamic>.from(json);
    }
    throw FormatException('无效的会话响应: $json');
  }

  // ========================================
  // 消息相关 API (Gateway: /message/** → im-message)
  // ========================================

  Future<Result<IMessage>> sendSingleMessage(Map<String, dynamic> message) {
    return _http.post<IMessage>(
      '/api/v1/message/single',
      service: 'message',
      data: {'message': message},
      fromJson: IMessage.fromPayload,
    );
  }

  Future<Result<IMessage>> sendGroupMessage(Map<String, dynamic> message) {
    return _http.post<IMessage>(
      '/api/v1/message/group',
      service: 'message',
      data: {'message': message},
      fromJson: IMessage.fromPayload,
    );
  }

  Future<Result<dynamic>> recallMessage(Map<String, dynamic> data) {
    return _http.post('/api/v1/message/recall',
        service: 'message', data: data);
  }

  // ========================================
  // 离线推送 token（Gateway: /message/** → im-message PushController）
  // 见 lucky-cloud/docs/push-notification.md
  // ========================================

  /// 注册/刷新设备推送 token（登录成功或厂商 token 刷新时调用）。
  Future<Result<dynamic>> registerPushToken(Map<String, dynamic> data) {
    return _http.post('/api/v1/push/token/register',
        service: 'message', data: data);
  }

  /// 注销设备推送 token（登出或关闭通知时调用）。
  Future<Result<dynamic>> unregisterPushToken(Map<String, dynamic> params) {
    return _http.request('/api/v1/push/token/unregister',
        method: 'POST', service: 'message', queryParameters: params);
  }

  Future<Result<List<IMessage>>> getSingleMessageList(
      Map<String, dynamic> data) {
    return _http.post<List<IMessage>>('/api/v1/message/single/list',
        service: 'message',
        data: _normalizeMessageHistoryQuery(data),
        fromJson: (json) => ApiResponse.parseList(
              json,
              (item) => IMessage.fromRecordVo(
                item,
                chatMessageType: MessageType.singleMessage.code,
              ),
            ));
  }

  Future<Result<List<IMessage>>> getGroupMessageList(
      Map<String, dynamic> data) {
    return _http.post<List<IMessage>>('/api/v1/message/group/list',
        service: 'message',
        data: _normalizeMessageHistoryQuery(data),
        fromJson: (json) => ApiResponse.parseList(
              json,
              (item) => IMessage.fromRecordVo(
                item,
                chatMessageType: MessageType.groupMessage.code,
              ),
            ));
  }

  /// 触发当前登录用户的离线消息补发。
  ///
  /// 用户身份由网关注入的 `X-User-Id` 头决定，后端不接受请求体传入（见 MessageController），
  /// 故此处不传任何 body。
  Future<Result<dynamic>> replayOfflineMessages() {
    return _http.post('/api/v1/message/offline/replay',
        service: 'message', data: const <String, dynamic>{});
  }

  /// 确认离线消息已送达。
  ///
  /// 后端据此从 outbox 删除记录；不 ACK 会导致每次重连补发时重复收到同一条消息。
  /// 确认人取自网关鉴权，请求体只带 messageId（`MessageAckDto`）。
  Future<Result<dynamic>> acknowledgeMessage(String messageId) {
    return _http.post('/api/v1/message/ack',
        service: 'message', data: {'messageId': messageId});
  }

  Future<Result<dynamic>> sendVideoMessage(Map<String, dynamic> message) {
    return _http.post('/api/v1/message/media/video',
        service: 'message', data: {'message': message});
  }

  // ========================================
  // 钱包 / 支付相关 API (Gateway: /wallet/** → im-wallet)
  // ========================================

  Future<Result<WalletVo>> createWallet(Map<String, dynamic> data) {
    return _http.post<WalletVo>(
      '/api/v1/wallet/create',
      service: 'wallet',
      data: data,
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<WalletVo>> createUserWallet(String userId) {
    return _http.post<WalletVo>(
      '/api/v1/wallet/user/$userId/create',
      service: 'wallet',
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<WalletVo>> getWalletByAddress(String address) {
    return _http.get<WalletVo>(
      '/api/v1/wallet/$address',
      service: 'wallet',
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<WalletVo>> getWalletByUser(String userId) {
    return _http.get<WalletVo>(
      '/api/v1/wallet/user/$userId',
      service: 'wallet',
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<List<TransactionVo>>> getTransactionsByAddress(
    String address,
    Map<String, dynamic> params,
  ) {
    return _http.get<List<TransactionVo>>(
      '/api/v1/wallet/$address/history',
      service: 'wallet',
      params: params,
      fromJson: (json) =>
          ApiResponse.parseList(json, TransactionVo.fromJson),
    );
  }

  Future<Result<List<TransactionVo>>> getTransactionsByUser(
    String userId,
    Map<String, dynamic> params,
  ) {
    return _http.get<List<TransactionVo>>(
      '/api/v1/wallet/user/$userId/history',
      service: 'wallet',
      params: params,
      fromJson: (json) =>
          ApiResponse.parseList(json, TransactionVo.fromJson),
    );
  }

  Future<Result<FeeVo>> fee() {
    return _http.get<FeeVo>(
      '/api/v1/payment/fee',
      service: 'wallet',
      fromJson: (json) => FeeVo.fromJson(json),
    );
  }

  Future<Result<dynamic>> pay(Map<String, dynamic> data) {
    return _http.post('/api/v1/payment/pay', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> transfer(Map<String, dynamic> data) {
    return _http.post('/api/v1/payment/transfer', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> confirmPayment(Map<String, dynamic> data) {
    return _http.post('/api/v1/payment/confirm', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> returnPayment(Map<String, dynamic> data) {
    return _http.post('/api/v1/payment/return', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> cancelPayment(Map<String, dynamic> data) {
    return _http.post('/api/v1/payment/cancel', service: 'wallet', data: data);
  }

  // ========================================
  // 文件相关 API (Gateway: /oss/** → im-oss)
  // ========================================

  Future<Result<Map<String, dynamic>>> uploadImage(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/v1/media/image/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  Future<Result<Map<String, dynamic>>> uploadAvatar(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/v1/media/avatar/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  Future<Result<Map<String, dynamic>>> uploadAudio(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/v1/media/audio/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  Future<Result<Map<String, dynamic>>> uploadFile(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/v1/file/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  // ========================================
  // 表情包 API (Gateway: /business/** → im-business)
  //
  // 注意：sticker 控制器只映射了带版本的路径 `/api/v1/{version}/sticker`，
  // 没有无版本的 `/api/v1/sticker`，故此处路径必须带 v1。
  // ========================================

  static const _stickerPrefix = '/api/v1/sticker';

  /// 表情包列表（全部上架的包）
  Future<Result<List<StickerPack>>> getStickerPacks() {
    return _http.get<List<StickerPack>>(
      '$_stickerPrefix/pack/list',
      service: 'business',
      fromJson: (json) => ApiResponse.parseList(json, StickerPack.fromJson),
    );
  }

  /// 某个包下的表情条目
  Future<Result<List<Sticker>>> getStickersByPack(String packId) {
    return _http.get<List<Sticker>>(
      '$_stickerPrefix/pack/$packId/items',
      service: 'business',
      fromJson: (json) => ApiResponse.parseList(json, Sticker.fromJson),
    );
  }

  /// 我收藏的单个表情
  Future<Result<List<Sticker>>> getFavoriteStickers(String userId) {
    return _http.get<List<Sticker>>(
      '$_stickerPrefix/favorite/list',
      service: 'business',
      params: {'userId': int.tryParse(userId) ?? userId},
      fromJson: (json) => ApiResponse.parseList(json, Sticker.fromFavoriteJson),
    );
  }

  /// 我收藏的表情包
  Future<Result<List<StickerPack>>> getCollectedStickerPacks(String userId) {
    return _http.get<List<StickerPack>>(
      '$_stickerPrefix/pack/collected',
      service: 'business',
      params: {'userId': int.tryParse(userId) ?? userId},
      fromJson: (json) => ApiResponse.parseList(json, StickerPack.fromJson),
    );
  }

  Future<Result<dynamic>> collectStickerPack(String packId, String userId) {
    return _http.post(
      '$_stickerPrefix/pack/$packId/collect?userId=${int.tryParse(userId) ?? userId}',
      service: 'business',
    );
  }

  Future<Result<dynamic>> uncollectStickerPack(String packId, String userId) {
    return _http.delete(
      '$_stickerPrefix/pack/$packId/collect?userId=${int.tryParse(userId) ?? userId}',
      service: 'business',
    );
  }

  /// 收藏一张图片为个人表情。
  /// 图片须先经 im-oss 上传拿到 url，这里只做登记（与 lucky-client 的 AddFavoriteSticker 一致）。
  Future<Result<Sticker>> addFavoriteSticker(Map<String, dynamic> data) {
    return _http.post<Sticker>(
      '$_stickerPrefix/favorite',
      service: 'business',
      data: data,
      fromJson: (json) => Sticker.fromFavoriteJson(json as Map<String, dynamic>),
    );
  }

  /// 取消收藏图片表情
  Future<Result<dynamic>> removeFavoriteSticker(String id, String userId) {
    return _http.delete(
      '$_stickerPrefix/favorite/$id?userId=${int.tryParse(userId) ?? userId}',
      service: 'business',
    );
  }

  // ========================================
  // WebRTC 媒体协商（SRS WHIP/WHEP）
  //
  // 端点由 im-live 在 join 后随 mediaSession 下发，不再硬编码——
  // 旧版 `/rtc/v1/publish|play` 的 JSON 握手已被后端废弃。
  // WHIP/WHEP 是标准协议：POST 的 body 直接是 SDP offer 文本（Content-Type: application/sdp），
  // 响应 body 直接是 SDP answer 文本，不套任何 JSON 信封。
  // ========================================

  /// WHIP：推流协商（发布本地音视频）
  Future<RTCSessionDescription> whipExchange({
    required String whipUrl,
    required String app,
    required String stream,
    required String sdp,
  }) {
    return _sdpExchange(baseUrl: whipUrl, app: app, stream: stream, sdp: sdp);
  }

  /// WHEP：拉流协商（订阅对端音视频）
  Future<RTCSessionDescription> whepExchange({
    required String whepUrl,
    required String app,
    required String stream,
    required String sdp,
  }) {
    return _sdpExchange(baseUrl: whepUrl, app: app, stream: stream, sdp: sdp);
  }

  Future<RTCSessionDescription> _sdpExchange({
    required String baseUrl,
    required String app,
    required String stream,
    required String sdp,
  }) async {
    if (baseUrl.isEmpty) {
      throw BusinessException('媒体服务地址为空');
    }

    final uri = Uri.parse(baseUrl).replace(queryParameters: {
      'app': app,
      'stream': stream,
    });

    final response = await _http.post<String>(
      uri.toString(),
      data: sdp,
      options: dio.Options(
        headers: {'Content-Type': 'application/sdp'},
        // 响应是纯 SDP 文本，不能按 JSON 解析
        responseType: dio.ResponseType.plain,
      ),
      fromJson: (json) => json?.toString() ?? '',
    );

    final answer = response.data;
    if (!response.isSuccess || answer == null || answer.isEmpty) {
      throw NetworkException(
        response.message.isNotEmpty ? response.message : '媒体协商失败',
        code: response.code,
      );
    }
    return RTCSessionDescription(answer, 'answer');
  }
}
