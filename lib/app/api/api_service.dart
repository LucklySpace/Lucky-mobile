import 'package:dio/dio.dart' as dio;
import 'package:flutter/foundation.dart';
import 'package:flutter_im/app/controller/user_controller.dart';
import 'package:flutter_im/app/models/models.dart';
import 'package:flutter_im/constants/app_message.dart';
import 'package:get/get.dart';

import '../../config/app_config.dart';
import '../../utils/api_response.dart';
import '../../utils/api_signer.dart';
import '../../utils/http.dart';
import '../../utils/slider_captcha.dart';
import 'api_client_factory.dart';
import 'im_account_api.dart';
import 'im_auth_api.dart';
import 'im_chat_api.dart';
import 'im_device_api.dart';
import 'im_file_api.dart';
import 'im_friend_api.dart';
import 'im_group_api.dart';
import 'im_message_api.dart';
import 'im_push_api.dart';
import 'im_ai_api.dart';
import 'im_lbs_api.dart';
import 'im_platform_api.dart';
import 'im_release_api.dart';
import 'im_sticker_api.dart';
import 'im_translation_api.dart';
import 'im_wallet_api.dart';

class ApiService extends GetxService {
  static ApiService get to => Get.find();

  late final Http _http;
  late final ImAuthApi _authApi;
  late final ImPushApi _pushApi;
  late final ImAccountApi _accountApi;
  late final ImUserApi _userApi;
  late final ImFriendApi _friendApi;
  late final ImGroupApi _groupApi;
  late final ImDeviceApi _deviceApi;
  late final ImChatApi _chatApi;
  late final ImMessageApi _messageApi;
  late final ImWalletApi _walletApi;
  late final ImFileApi _fileApi;
  late final ImStickerApi _stickerApi;
  late final ImAiApi _aiApi;
  late final ImLbsApi _lbsApi;
  late final ImPlatformApi _platformApi;
  late final ImReleaseApi _releaseApi;
  late final ImTranslationApi _translationApi;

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

    // Retrofit 客户端必须在 Http.init 之后装配，确保复用已配置拦截器的 Dio。
    _authApi = ImAuthApi.acquire();
    _pushApi = ImPushApi.acquire();
    _accountApi = ImAccountApi.acquire();
    _userApi = ImUserApi.acquire();
    _friendApi = ImFriendApi.acquire();
    _groupApi = ImGroupApi.acquire();
    _deviceApi = ImDeviceApi.acquire();
    _chatApi = ImChatApi.acquire();
    _messageApi = ImMessageApi.acquire();
    _walletApi = ImWalletApi.acquire();
    _fileApi = ImFileApi.acquire();
    _stickerApi = ImStickerApi.acquire();
    _aiApi = ImAiApi.acquire();
    _lbsApi = ImLbsApi.acquire();
    _platformApi = ImPlatformApi.acquire();
    _releaseApi = ImReleaseApi.acquire();
    _translationApi = ImTranslationApi.acquire();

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

  Future<Result<LoginResponse>> login(Map<String, dynamic> data) {
    return ImApiFactory.execute<LoginResponse>(
      () => _authApi.login(data),
      fromJson: ImApiFactory.mapDecoder(LoginResponse.fromJson),
    );
  }

  /// 登录二次验证-发码：凭票据向绑定手机发送验证码（客户端不接触明文手机号）。
  Future<Result<dynamic>> loginVerifySms(String ticket) {
    return ImApiFactory.execute(
      () => _authApi.sendLoginVerifySms({'ticket': ticket}),
    );
  }

  /// 登录二次验证-校验：验证码通过后返回完整登录结果（令牌+连接端点）。
  Future<Result<LoginResponse>> loginVerify(String ticket, String code) {
    return ImApiFactory.execute<LoginResponse>(
      () => _authApi.verifyLogin({'ticket': ticket, 'code': code}),
      fromJson: ImApiFactory.mapDecoder(LoginResponse.fromJson),
    );
  }

  Future<Result<dynamic>> logout() {
    return ImApiFactory.execute(_authApi.logout);
  }

  /// 修改当前账号密码。调用方负责先用服务端 RSA 公钥加密新旧密码。
  Future<Result<bool>> changePassword(Map<String, dynamic> data) {
    return ImApiFactory.execute<bool>(
      () => _accountApi.changePassword(data),
      fromJson: _parseBooleanResult,
    );
  }

  /// 删除当前登录用户资料。目标身份由网关提供，客户端不传 userId。
  Future<Result<bool>> deleteCurrentUser() {
    return ImApiFactory.execute<bool>(
      _userApi.deleteCurrentUser,
      fromJson: _parseBooleanResult,
    );
  }

  static bool _parseBooleanResult(dynamic json) =>
      json == true ||
      (json is Map && (json['success'] == true || json['value'] == true));

  Future<Result<String>> askAi(String text) {
    return ImApiFactory.execute<String>(
      () => _aiApi.ask(text),
      fromJson: (json) => json?.toString() ?? '',
    );
  }

  Future<Result<Map<String, dynamic>>> translateMessage({
    required String messageId,
    required String text,
    required String targetLang,
  }) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _translationApi.translate({
        'messageId': messageId,
        'text': text,
        'targetLang': targetLang,
        'style': 'DEFAULT',
        'refresh': false,
      }),
      fromJson: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// 对已上传的聊天图片做 OCR，按服务端返回顺序拼接文本行。
  Future<Result<String>> recognizeImageText(String url) {
    return ImApiFactory.execute<String>(
      () => _platformApi.recognizeImageUrl(url),
      fromJson: (json) {
        if (json is! Map) return '';
        final results = json['results'];
        if (results is! List) return '';
        return results
            .whereType<List>()
            .expand((group) => group)
            .whereType<Map>()
            .map((item) => item['text']?.toString().trim() ?? '')
            .where((text) => text.isNotEmpty)
            .join('\n');
      },
    );
  }

  /// 公开 Release API：204 被归一化为成功且 data=null，调用方据此表示“无更新”。
  Future<Result<ReleaseInfo>> checkRelease({
    required String currentVersion,
    required int currentBuildNumber,
    required String platform,
    String? arch,
    String? packageType,
    String? variant,
    required String channel,
    required String deviceId,
  }) {
    return ImApiFactory.execute<ReleaseInfo>(
      () => _releaseApi.latest(
        AppConfig.releaseAppCode,
        currentVersion,
        currentBuildNumber,
        platform,
        arch,
        packageType,
        variant,
        channel,
        deviceId,
      ),
      fromJson: ReleaseInfo.fromJson,
    );
  }

  // ========================================
  // 定位/地图 API (Gateway: /lbs/** → im-lbs)
  // key 只在服务端；静态图经服务端代理，供应商无此能力时 404（客户端瓦片降级）
  // ========================================

  /// 逆地理编码：坐标 → 地址（选点页初始地址）
  Future<Result<dynamic>> lbsRegeo(double lat, double lng) {
    return ImApiFactory.execute(() => _lbsApi.regeo(lat, lng));
  }

  /// 周边 POI（选点页「附近地点」，按距离排序）
  Future<Result<dynamic>> lbsPoiAround(double lat, double lng,
      {String? keyword, int pageSize = 20}) {
    return ImApiFactory.execute(
      () => _lbsApi.poiAround(
        lat,
        lng,
        keyword?.isNotEmpty == true ? keyword : null,
        pageSize,
      ),
    );
  }

  /// 关键词搜索 POI
  Future<Result<dynamic>> lbsPoiSearch(String keyword, {String? city}) {
    return ImApiFactory.execute(
      () => _lbsApi.poiSearch(
        keyword,
        city?.isNotEmpty == true ? city : null,
      ),
    );
  }

  /// 实时位置共享：上报本端位置（首报即入房间），返回房间全部在场成员
  Future<Result<dynamic>> lbsShareUpdate(
      String sessionId, double lat, double lng) {
    return ImApiFactory.execute(
      () => _lbsApi.shareUpdate({
        'sessionId': sessionId,
        'lat': lat,
        'lng': lng,
      }),
    );
  }

  /// 实时位置共享：退出
  Future<Result<dynamic>> lbsShareLeave(String sessionId) {
    return ImApiFactory.execute(() => _lbsApi.shareLeave(sessionId));
  }

  /// 实时位置共享：旁观拉取成员位置
  Future<Result<dynamic>> lbsShareMembers(String sessionId) {
    return ImApiFactory.execute(() => _lbsApi.shareMembers(sessionId));
  }

  /// 上报当前用户位置。坐标只发给 LBS 服务，不写本地持久化。
  Future<Result<dynamic>> reportCurrentLocation({
    required double latitude,
    required double longitude,
  }) {
    return ImApiFactory.execute(
      () => _lbsApi.reportLocation({
        'latitude': latitude,
        'longitude': longitude,
      }),
    );
  }

  Future<Result<List<Map<String, dynamic>>>> getNearbyPeople({
    double radius = 5000,
    int limit = 20,
    int page = 1,
  }) {
    return ImApiFactory.execute<List<Map<String, dynamic>>>(
      () => _lbsApi.nearby({
        'radius': radius,
        'limit': limit,
        'page': page,
      }),
      fromJson: ApiResponse.extractItemMaps,
    );
  }

  Future<Result<LoginResponse>> refreshToken(String refreshTokenValue) {
    return ImApiFactory.execute<LoginResponse>(
      () => _authApi.refreshToken(refreshTokenValue, refreshTokenValue),
      fromJson: ImApiFactory.mapDecoder(LoginResponse.fromJson),
    );
  }

  /// 签发滑动验证码 challenge（发送短信验证码的前置步骤）。
  ///
  /// 服务端把 challenge 绑定到 手机号 + 客户端 IP + 设备 ID 上，一次性消费。
  /// 设备 ID 未显式传头时由服务端按 `User-Agent + IP` 摘要推导（见 RequestContextUtil），
  /// 因此本接口与随后的 [sendSms] 必须来自同一客户端、且都不带 `X-Device-Id`，否则校验不通过。
  Future<Result<SliderCaptchaChallenge>> getSliderCaptchaChallenge(
      String phone) {
    return ImApiFactory.execute<SliderCaptchaChallenge>(
      () => _authApi.sliderChallenge(phone),
      fromJson: ImApiFactory.mapDecoder(SliderCaptchaChallenge.fromJson),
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
    return ImApiFactory.execute(
      () => _authApi.sendSms({
        'phone': phone,
        ...captcha.toQueryParams(),
      }),
    );
  }

  Future<Result<QRCodeResponse>> getQRCode(Map<String, dynamic> params) {
    return ImApiFactory.execute<QRCodeResponse>(
      () => _authApi.qrcode(params),
      fromJson: ImApiFactory.mapDecoder(QRCodeResponse.fromJson),
    );
  }

  Future<Result<QRCodeStatusResponse>> scanQRCode(Map<String, dynamic> data) {
    return ImApiFactory.execute<QRCodeStatusResponse>(
      () => _authApi.scanQrcode(data),
      fromJson: ImApiFactory.mapDecoder(QRCodeStatusResponse.fromJson),
    );
  }

  Future<Result<QRCodeStatusResponse>> checkQRCodeStatus(
      Map<String, dynamic> params) {
    return ImApiFactory.execute<QRCodeStatusResponse>(
      () => _authApi.qrcodeStatus(params),
      fromJson: ImApiFactory.mapDecoder(QRCodeStatusResponse.fromJson),
    );
  }

  Future<Result<Map<String, dynamic>>> getPublicKey() {
    return ImApiFactory.execute<Map<String, dynamic>>(
      _authApi.publicKey,
      fromJson: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  Future<Result<dynamic>> getOnlineStatus(Map<String, dynamic> params) {
    return ImApiFactory.execute(() => _authApi.onlineStatus(params));
  }

  Future<Result<User>> getUserInfo(Map<String, dynamic> params) {
    return ImApiFactory.execute<User>(
      () => _authApi.userInfo(params),
      fromJson: ImApiFactory.mapDecoder(User.fromJson),
    );
  }

  // ========================================
  // 用户 / 好友相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<bool>> updateUserInfo(Map<String, dynamic> data) {
    return ImApiFactory.execute<bool>(
      () => _userApi.update(data),
      fromJson: (json) {
        if (json is Map) {
          return json['success'] == true;
        }
        return true;
      },
    );
  }

  Future<Result<List<Friend>>> getFriendList(Map<String, dynamic> params) {
    return ImApiFactory.execute<List<Friend>>(
      () => _friendApi.contacts(params),
      fromJson: (json) => ApiResponse.parseList(json, Friend.fromJson),
    );
  }

  Future<Result<List<Group>>> getGroupList(Map<String, dynamic> params) {
    return ImApiFactory.execute<List<Group>>(
      () => _groupApi.groups(params),
      fromJson: (json) => ApiResponse.parseList(json, Group.fromJson),
    );
  }

  Future<Result<List<FriendRequest>>> getRequestFriendList(
      Map<String, dynamic> params) {
    return ImApiFactory.execute<List<FriendRequest>>(
      () => _friendApi.requests(params),
      fromJson: (json) => ApiResponse.parseList(json, FriendRequest.fromJson),
    );
  }

  Future<Result<Friend>> getFriendInfo(Map<String, dynamic> data) {
    return ImApiFactory.execute<Friend>(
      () => _friendApi.friendInfo(data),
      fromJson: ImApiFactory.mapDecoder(Friend.fromJson),
    );
  }

  Future<Result<List<Friend>>> searchFriendInfoList(Map<String, dynamic> data) {
    return ImApiFactory.execute<List<Friend>>(
      () => _friendApi.search(data),
      fromJson: (json) => ApiResponse.parseList(json, Friend.fromJson),
    );
  }

  Future<Result<dynamic>> requestContact(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _friendApi.requestContact(data));
  }

  Future<Result<dynamic>> approveContact(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _friendApi.approveContact(data));
  }

  Future<Result<dynamic>> deleteContact(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _friendApi.deleteContact(data));
  }

  Future<Result<dynamic>> updateFriendRemark(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _friendApi.updateRemark(data));
  }

  /// 黑名单列表（仅自己可见；不含已到期的临时拉黑）
  Future<Result<List<Friend>>> getBlacklist(Map<String, dynamic> params) {
    return ImApiFactory.execute<List<Friend>>(
      () => _friendApi.blacklist(params),
      fromJson: (json) => ApiResponse.parseList(json, Friend.fromJson),
    );
  }

  /// 拉黑（单向：对方无感知）
  Future<Result<dynamic>> blockFriend(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _friendApi.block(data));
  }

  /// 解除拉黑
  Future<Result<dynamic>> unblockFriend(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _friendApi.unblock(data));
  }

  // ========================================
  // 群组相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<Map<String, GroupMember>>> getGroupMembers(
      Map<String, dynamic> data) {
    return ImApiFactory.execute<Map<String, GroupMember>>(
      () => _groupApi.members(data),
      fromJson: GroupMember.parseMembersResponse,
    );
  }

  Future<Result<dynamic>> approveGroup(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.approve(data));
  }

  Future<Result<dynamic>> quitGroup(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.quit(data));
  }

  /// 创建群聊
  Future<Result<dynamic>> createGroup(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.create(data));
  }

  /// 邀请用户加入已有群聊
  Future<Result<dynamic>> inviteGroupMembers(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.invite(data));
  }

  Future<Result<List<GroupInviteRequest>>> getGroupInviteList(
      Map<String, dynamic> data) {
    return ImApiFactory.execute<List<GroupInviteRequest>>(
      () => _groupApi.invites(data),
      fromJson: (json) =>
          ApiResponse.parseList(json, GroupInviteRequest.fromJson),
    );
  }

  Future<Result<Group>> getGroupInfo(Map<String, dynamic> data) {
    return ImApiFactory.execute<Group>(
      () => _groupApi.info(data),
      fromJson: ImApiFactory.mapDecoder(Group.fromJson),
    );
  }

  Future<Result<dynamic>> updateGroupInfo(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.update(data));
  }

  Future<Result<dynamic>> kickGroupMember(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.kickMember(data));
  }

  Future<Result<dynamic>> setGroupAdmin(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.setAdmin(data));
  }

  Future<Result<dynamic>> transferGroupOwner(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.transferOwner(data));
  }

  Future<Result<dynamic>> muteGroupMember(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.muteMember(data));
  }

  Future<Result<dynamic>> muteGroupAll(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.muteAll(data));
  }

  Future<Result<dynamic>> dismissGroup(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.dismiss(data));
  }

  Future<Result<dynamic>> setGroupAnnouncement(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.setAnnouncement(data));
  }

  Future<Result<dynamic>> setGroupJoinMode(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.setJoinMode(data));
  }

  Future<Result<dynamic>> updateGroupMember(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _groupApi.updateMember(data));
  }

  // ========================================
  // 已登录设备 API (Gateway: /business/** → im-business)
  // ========================================

  /// 已登录设备列表。返回的是**此刻还连着的端**（服务端读在线注册表），不是历史登录记录。
  /// [deviceType] 传本端类型，服务端据此标记「本机」。
  Future<Result<Map<String, dynamic>>> getDeviceList(
      Map<String, dynamic> params) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _deviceApi.devices(params),
      fromJson: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// 把本人某一端踢下线（该端会收到 104 FORCE_LOGOUT 并断开）
  Future<Result<bool>> logoutDevice(Map<String, dynamic> data) {
    return ImApiFactory.execute<bool>(
      () => _deviceApi.logout(data),
      fromJson: (json) => true,
    );
  }

  // ========================================
  // 会话相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<List<Chats>>> getChatList(Map<String, dynamic> data) {
    return ImApiFactory.execute<List<Chats>>(
      () => _chatApi.chats(_normalizeChatCommand(data)),
      fromJson: (json) => ApiResponse.parseList(json, Chats.fromJson),
    );
  }

  Future<Result<Chats>> getChat(Map<String, dynamic> params) {
    return ImApiFactory.execute<Chats>(
      () => _chatApi.chat(_normalizeChatCommand(params)),
      fromJson: (json) => Chats.fromJson(_unwrapChatSession(json)),
    );
  }

  Future<Result<dynamic>> readChat(Map<String, dynamic> data) {
    return ImApiFactory.execute(
      () => _chatApi.read(_normalizeChatCommand(data)),
    );
  }

  Future<Result<Chats>> createChat(Map<String, dynamic> data) {
    return ImApiFactory.execute<Chats>(
      () => _chatApi.create(_normalizeChatCommand(data)),
      fromJson: (json) {
        final chat = Chats.fromJson(_unwrapChatSession(json));
        if (chat.chatId.isEmpty) {
          throw const FormatException('服务端返回的会话缺少 chatId');
        }
        return chat;
      },
    );
  }

  /// 更新会话设置（置顶、免打扰），与后端 POST /api/v1/chat/update 对齐
  Future<Result<Chats>> updateChatSettings(Map<String, dynamic> data) {
    return ImApiFactory.execute<Chats>(
      () => _chatApi.update(_normalizeChatCommand(data)),
      fromJson: (json) => Chats.fromJson(_unwrapChatSession(json)),
    );
  }

  /// 清空会话未读并推进已读游标（用户侧清空，不删服务端消息存档）
  Future<Result<void>> clearChatHistory(Map<String, dynamic> data) {
    return ImApiFactory.execute<void>(
      () => _chatApi.clear(_normalizeChatCommand(data)),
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
    return ImApiFactory.execute<IMessage>(
      () => _messageApi.sendSingle({'message': message}),
      fromJson: IMessage.fromPayload,
    );
  }

  Future<Result<IMessage>> sendGroupMessage(Map<String, dynamic> message) {
    return ImApiFactory.execute<IMessage>(
      () => _messageApi.sendGroup({'message': message}),
      fromJson: IMessage.fromPayload,
    );
  }

  Future<Result<dynamic>> recallMessage(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _messageApi.recall(data));
  }

  // ========================================
  // 离线推送 token（Gateway: /push/** → im-push）
  // ========================================

  /// 注册/刷新设备推送 token（登录成功或厂商 token 刷新时调用）。
  Future<Result<dynamic>> registerPushToken(Map<String, dynamic> data) {
    return ImApiFactory.execute<dynamic>(() => _pushApi.register(data));
  }

  /// 注销设备推送 token（登出或关闭通知时调用）。
  Future<Result<dynamic>> unregisterPushToken(Map<String, dynamic> params) {
    return ImApiFactory.execute<dynamic>(() => _pushApi.unregister(
          params['deviceId']?.toString() ?? '',
          params['channel']?.toString(),
        ));
  }

  Future<Result<List<IMessage>>> getSingleMessageList(
      Map<String, dynamic> data) {
    return ImApiFactory.execute<List<IMessage>>(
      () => _messageApi.singleHistory(_normalizeMessageHistoryQuery(data)),
      fromJson: (json) => ApiResponse.parseList(
        json,
        (item) => IMessage.fromRecordVo(
          item,
          chatMessageType: MessageType.singleMessage.code,
        ),
      ),
    );
  }

  Future<Result<List<IMessage>>> getGroupMessageList(
      Map<String, dynamic> data) {
    return ImApiFactory.execute<List<IMessage>>(
      () => _messageApi.groupHistory(_normalizeMessageHistoryQuery(data)),
      fromJson: (json) => ApiResponse.parseList(
        json,
        (item) => IMessage.fromRecordVo(
          item,
          chatMessageType: MessageType.groupMessage.code,
        ),
      ),
    );
  }

  /// 触发当前登录用户的离线消息补发。
  ///
  /// 用户身份由网关注入的 `X-User-Id` 头决定，后端不接受请求体传入（见 MessageController），
  /// 故此处不传任何 body。
  /// 带上本端 deviceType：服务端在 per-device 同步开启时据此「按槽推」同步批（P2，双写观察）。
  /// per-device 未开启时该参数无副作用（服务端队列为空）；per-user 补投始终是权威主链路。
  Future<Result<dynamic>> replayOfflineMessages() {
    return ImApiFactory.execute(
      () => _messageApi.replayOffline(AppConfig.deviceType),
    );
  }

  /// 确认离线消息已送达。
  ///
  /// 后端据此从 outbox 删除记录；不 ACK 会导致每次重连补发时重复收到同一条消息。
  /// 确认人取自网关鉴权，请求体只带 messageId（`MessageAckDto`）。
  /// 带上本端 deviceType：per-device 同步开启时据此从对应设备槽队列删除该消息，让 per-device 队列自清；
  /// 未开启/服务端队列为空时无副作用。per-user 的 outbox 清理仍走 messageId（现状不变）。
  Future<Result<dynamic>> acknowledgeMessage(String messageId) {
    return ImApiFactory.execute(
      () => _messageApi.acknowledge({
        'messageId': messageId,
        'deviceType': AppConfig.deviceType,
      }),
    );
  }

  Future<Result<dynamic>> sendVideoMessage(Map<String, dynamic> message) {
    return ImApiFactory.execute(
      () => _messageApi.sendVideo({'message': message}),
    );
  }

  // ========================================
  // 钱包 / 支付相关 API (Gateway: /wallet/** → im-wallet)
  // ========================================

  Future<Result<WalletVo>> createWallet(Map<String, dynamic> data) {
    return ImApiFactory.execute<WalletVo>(
      () => _walletApi.create(data),
      fromJson: ImApiFactory.mapDecoder(WalletVo.fromJson),
    );
  }

  Future<Result<WalletVo>> createUserWallet(String userId) {
    return ImApiFactory.execute<WalletVo>(
      () => _walletApi.createForUser(userId),
      fromJson: ImApiFactory.mapDecoder(WalletVo.fromJson),
    );
  }

  Future<Result<WalletVo>> getWalletByAddress(String address) {
    return ImApiFactory.execute<WalletVo>(
      () => _walletApi.byAddress(address),
      fromJson: ImApiFactory.mapDecoder(WalletVo.fromJson),
    );
  }

  Future<Result<WalletVo>> getWalletByUser(String userId) {
    return ImApiFactory.execute<WalletVo>(
      () => _walletApi.byUser(userId),
      fromJson: ImApiFactory.mapDecoder(WalletVo.fromJson),
    );
  }

  Future<Result<List<TransactionVo>>> getTransactionsByAddress(
    String address,
    Map<String, dynamic> params,
  ) {
    return ImApiFactory.execute<List<TransactionVo>>(
      () => _walletApi.transactionsByAddress(address, params),
      fromJson: (json) => ApiResponse.parseList(json, TransactionVo.fromJson),
    );
  }

  Future<Result<List<TransactionVo>>> getTransactionsByUser(
    String userId,
    Map<String, dynamic> params,
  ) {
    return ImApiFactory.execute<List<TransactionVo>>(
      () => _walletApi.transactionsByUser(userId, params),
      fromJson: (json) => ApiResponse.parseList(json, TransactionVo.fromJson),
    );
  }

  Future<Result<FeeVo>> fee() {
    return ImApiFactory.execute<FeeVo>(
      _walletApi.fee,
      fromJson: ImApiFactory.mapDecoder(FeeVo.fromJson),
    );
  }

  Future<Result<dynamic>> pay(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _walletApi.pay(data));
  }

  Future<Result<dynamic>> transfer(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _walletApi.transfer(data));
  }

  Future<Result<dynamic>> confirmPayment(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _walletApi.confirm(data));
  }

  Future<Result<dynamic>> returnPayment(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _walletApi.returnPayment(data));
  }

  Future<Result<dynamic>> cancelPayment(Map<String, dynamic> data) {
    return ImApiFactory.execute(() => _walletApi.cancel(data));
  }

  // ========================================
  // 文件相关 API (Gateway: /oss/** → im-oss)
  // ========================================

  Future<Result<Map<String, dynamic>>> uploadImage(
      String identifier, dio.FormData data) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.uploadImage(identifier, data),
      fromJson: _parseMap,
    );
  }

  Future<Result<Map<String, dynamic>>> uploadAvatar(
      String identifier, dio.FormData data) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.uploadAvatar(identifier, data),
      fromJson: _parseMap,
    );
  }

  Future<Result<Map<String, dynamic>>> uploadAudio(
      String identifier, dio.FormData data) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.uploadAudio(identifier, data),
      fromJson: _parseMap,
    );
  }

  Future<Result<Map<String, dynamic>>> uploadFile(
      String identifier, dio.FormData data) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.uploadFile(identifier, data),
      fromJson: _parseMap,
    );
  }

  /// 分片续传：查进度（续传/秒传的单一权威）。
  /// 返回 FileUploadProgressVo：{ isNew, isFinish, path, uploadId, undoneChunkMap（缺片号→预签名PUT URL） }
  Future<Result<Map<String, dynamic>>> checkMultipartUpload(String identifier) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.checkMultipart(identifier),
      fromJson: _parseMap,
    );
  }

  /// 分片续传：初始化。返回 FileChunkVo：{ uploadUrl（分片号→预签名PUT URL）, uploadId }
  Future<Result<Map<String, dynamic>>> initMultipartUpload(
      Map<String, dynamic> payload) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.initMultipart(payload),
      fromJson: _parseMap,
    );
  }

  /// 分片续传：合并（后端 @PostMapping，identifier 作 query、无请求体）。返回 FileVo。
  Future<Result<Map<String, dynamic>>> mergeMultipartUpload(String identifier) {
    return ImApiFactory.execute<Map<String, dynamic>>(
      () => _fileApi.mergeMultipart(identifier),
      fromJson: _parseMap,
    );
  }

  static Map<String, dynamic> _parseMap(dynamic json) =>
      Map<String, dynamic>.from(json as Map);

  // ========================================
  // 表情包 API (Gateway: /business/** → im-business)
  //
  // 注意：sticker 控制器只映射了带版本的路径 `/api/v1/{version}/sticker`，
  // 没有无版本的 `/api/v1/sticker`，故此处路径必须带 v1。
  // ========================================

  /// 表情包列表（全部上架的包）
  Future<Result<List<StickerPack>>> getStickerPacks() {
    return ImApiFactory.execute<List<StickerPack>>(
      _stickerApi.packs,
      fromJson: (json) => ApiResponse.parseList(json, StickerPack.fromJson),
    );
  }

  /// 某个包下的表情条目
  Future<Result<List<Sticker>>> getStickersByPack(String packId) {
    return ImApiFactory.execute<List<Sticker>>(
      () => _stickerApi.packItems(packId),
      fromJson: (json) => ApiResponse.parseList(json, Sticker.fromJson),
    );
  }

  /// 我收藏的单个表情
  Future<Result<List<Sticker>>> getFavoriteStickers(String userId) {
    return ImApiFactory.execute<List<Sticker>>(
      () => _stickerApi.favorites(userId),
      fromJson: (json) => ApiResponse.parseList(json, Sticker.fromFavoriteJson),
    );
  }

  /// 我收藏的表情包
  Future<Result<List<StickerPack>>> getCollectedStickerPacks(String userId) {
    return ImApiFactory.execute<List<StickerPack>>(
      () => _stickerApi.collectedPacks(userId),
      fromJson: (json) => ApiResponse.parseList(json, StickerPack.fromJson),
    );
  }

  Future<Result<dynamic>> collectStickerPack(String packId, String userId) {
    return ImApiFactory.execute(
      () => _stickerApi.collectPack(packId, userId),
    );
  }

  Future<Result<dynamic>> uncollectStickerPack(String packId, String userId) {
    return ImApiFactory.execute(
      () => _stickerApi.uncollectPack(packId, userId),
    );
  }

  /// 收藏一张图片为个人表情。
  /// 图片须先经 im-oss 上传拿到 url，这里只做登记（与 lucky-client 的 AddFavoriteSticker 一致）。
  Future<Result<Sticker>> addFavoriteSticker(Map<String, dynamic> data) {
    return ImApiFactory.execute<Sticker>(
      () => _stickerApi.addFavorite(data),
      fromJson: (json) =>
          Sticker.fromFavoriteJson(json as Map<String, dynamic>),
    );
  }

  /// 取消收藏图片表情
  Future<Result<dynamic>> removeFavoriteSticker(String id, String userId) {
    return ImApiFactory.execute(
      () => _stickerApi.removeFavorite(id, userId),
    );
  }

  // ========================================
  // 风控：举报 / 申诉 / 我的处罚 (Gateway: /business/** → im-business)
  //
  // 这三个接口没走 Retrofit 声明，直接用 ImApiFactory.dio 直连（复用同一套鉴权/签名/401 拦截器），
  // 避免为三个端点新增一份 codegen。reporter / appellant 身份由网关从 token 注入，body 不传。
  // ========================================

  /// 提交举报。body: {requestId, targetType, targetId, reason, description?}。
  /// 只关心是否受理成功，故返回 Result<dynamic>（调用方判 isSuccess）。
  Future<Result<dynamic>> submitReport(Map<String, dynamic> body) {
    final url = '${ImApiFactory.baseUrl('business')}/api/v1/risk/reports';
    return ImApiFactory.execute<dynamic>(
      () => ImApiFactory.dio.post(url, data: body).then((r) => r.data),
    );
  }

  /// 提交处罚申诉。body: {requestId, punishmentId, reason}。
  Future<Result<dynamic>> submitAppeal(Map<String, dynamic> body) {
    final url = '${ImApiFactory.baseUrl('business')}/api/v1/risk/appeals';
    return ImApiFactory.execute<dynamic>(
      () => ImApiFactory.dio.post(url, data: body).then((r) => r.data),
    );
  }

  /// 我的处罚列表（后端裸数组；经网关信封时 data 即该数组，两种形态 fromJson 均收到 List）。
  Future<Result<List<RiskPunishment>>> myPunishments() {
    final url =
        '${ImApiFactory.baseUrl('business')}/api/v1/risk/punishments/mine';
    return ImApiFactory.execute<List<RiskPunishment>>(
      () => ImApiFactory.dio.get(url).then((r) => r.data),
      fromJson: (json) => json is List
          ? json
              .whereType<Map>()
              .map((e) => RiskPunishment.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : <RiskPunishment>[],
    );
  }
}
