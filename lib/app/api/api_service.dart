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
        final headers = <String, String>{};
        final token = _token;
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Bearer $token';
        }
        return headers;
      },
      onGlobalError: (message) {
        debugPrint('API: $message');
      },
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
          ...options.queryParameters ?? {},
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

  static const _authPrefix = '/api/auth';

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

  Future<Result<dynamic>> sendSms(Map<String, dynamic> params) {
    return _http.get('$_authPrefix/sms', service: 'auth', params: params);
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
      '/api/user/update',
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
    return _http.get<List<Friend>>('/api/relationship/contacts/list',
        service: 'business',
        params: params,
        fromJson: (json) =>
            ApiResponse.parseList(json, Friend.fromJson));
  }

  Future<Result<List<Group>>> getGroupList(Map<String, dynamic> params) {
    return _http.get<List<Group>>('/api/relationship/groups/list',
        service: 'business',
        params: params,
        fromJson: (json) =>
            ApiResponse.parseList(json, Group.fromJson));
  }

  Future<Result<List<FriendRequest>>> getRequestFriendList(
      Map<String, dynamic> params) {
    return _http.get<List<FriendRequest>>('/api/relationship/newFriends/list',
        service: 'business',
        params: params,
        fromJson: (json) =>
            ApiResponse.parseList(json, FriendRequest.fromJson));
  }

  Future<Result<Friend>> getFriendInfo(Map<String, dynamic> data) {
    return _http.post<Friend>(
      '/api/relationship/getFriendInfo',
      service: 'business',
      data: data,
      fromJson: (json) => Friend.fromJson(json),
    );
  }

  Future<Result<List<Friend>>> searchFriendInfoList(Map<String, dynamic> data) {
    return _http.post<List<Friend>>(
      '/api/relationship/search/getFriendInfoList',
      service: 'business',
      data: data,
      fromJson: (json) =>
          ApiResponse.parseList(json, Friend.fromJson),
    );
  }

  Future<Result<dynamic>> requestContact(Map<String, dynamic> data) {
    return _http.post('/api/relationship/requestContact',
        service: 'business', data: data);
  }

  Future<Result<dynamic>> approveContact(Map<String, dynamic> data) {
    return _http.post('/api/relationship/approveContact',
        service: 'business', data: data);
  }

  Future<Result<dynamic>> deleteContact(Map<String, dynamic> data) {
    return _http.post('/api/relationship/deleteFriendById',
        service: 'business', data: data);
  }

  Future<Result<dynamic>> updateFriendRemark(Map<String, dynamic> data) {
    return _http.post('/api/relationship/updateFriendRemark',
        service: 'business', data: data);
  }

  // ========================================
  // 群组相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<Map<String, GroupMember>>> getGroupMembers(
      Map<String, dynamic> data) {
    return _http.post<Map<String, GroupMember>>('/api/group/member',
        service: 'business', data: data,
        fromJson: GroupMember.parseMembersResponse);
  }

  Future<Result<dynamic>> approveGroup(Map<String, dynamic> data) {
    return _http.post('/api/group/approve', service: 'business', data: data);
  }

  Future<Result<dynamic>> quitGroup(Map<String, dynamic> data) {
    return _http.post('/api/group/quit', service: 'business', data: data);
  }

  /// 创建群聊
  Future<Result<dynamic>> createGroup(Map<String, dynamic> data) {
    return _http.post('/api/group/create', service: 'business', data: data);
  }

  /// 邀请用户加入已有群聊
  Future<Result<dynamic>> inviteGroupMembers(Map<String, dynamic> data) {
    return _http.post('/api/group/invite', service: 'business', data: data);
  }

  Future<Result<List<GroupInviteRequest>>> getGroupInviteList(
      Map<String, dynamic> data) {
    return _http.post<List<GroupInviteRequest>>(
      '/api/group/invite/list',
      service: 'business',
      data: data,
      fromJson: (json) =>
          ApiResponse.parseList(json, GroupInviteRequest.fromJson),
    );
  }

  Future<Result<Group>> getGroupInfo(Map<String, dynamic> data) {
    return _http.post<Group>(
      '/api/group/info',
      service: 'business',
      data: data,
      fromJson: (json) => Group.fromJson(json),
    );
  }

  Future<Result<dynamic>> updateGroupInfo(Map<String, dynamic> data) {
    return _http.post('/api/group/update', service: 'business', data: data);
  }

  Future<Result<dynamic>> kickGroupMember(Map<String, dynamic> data) {
    return _http.post('/api/group/member/kick', service: 'business', data: data);
  }

  Future<Result<dynamic>> setGroupAdmin(Map<String, dynamic> data) {
    return _http.post('/api/group/member/setAdmin', service: 'business', data: data);
  }

  Future<Result<dynamic>> transferGroupOwner(Map<String, dynamic> data) {
    return _http.post('/api/group/transferOwner', service: 'business', data: data);
  }

  Future<Result<dynamic>> muteGroupMember(Map<String, dynamic> data) {
    return _http.post('/api/group/member/mute', service: 'business', data: data);
  }

  Future<Result<dynamic>> muteGroupAll(Map<String, dynamic> data) {
    return _http.post('/api/group/muteAll', service: 'business', data: data);
  }

  Future<Result<dynamic>> dismissGroup(Map<String, dynamic> data) {
    return _http.post('/api/group/dismiss', service: 'business', data: data);
  }

  Future<Result<dynamic>> setGroupAnnouncement(Map<String, dynamic> data) {
    return _http.post('/api/group/announcement', service: 'business', data: data);
  }

  Future<Result<dynamic>> setGroupJoinMode(Map<String, dynamic> data) {
    return _http.post('/api/group/setJoinMode', service: 'business', data: data);
  }

  Future<Result<dynamic>> updateGroupMember(Map<String, dynamic> data) {
    return _http.post('/api/group/member/update', service: 'business', data: data);
  }

  // ========================================
  // 会话相关 API (Gateway: /business/** → im-business)
  // ========================================

  Future<Result<List<Chats>>> getChatList(Map<String, dynamic> data) {
    return _http.post<List<Chats>>('/api/chat/list',
        service: 'business',
        data: _normalizeChatCommand(data),
        fromJson: (json) =>
            ApiResponse.parseList(json, Chats.fromJson));
  }

  Future<Result<Chats>> getChat(Map<String, dynamic> params) {
    final normalized = Map<String, dynamic>.from(params);
    for (final key in ['ownerId', 'sessionId']) {
      final value = normalized[key];
      if (value != null) {
        normalized[key] = int.tryParse(value.toString()) ?? value;
      }
    }
    return _http.get<Chats>(
      '/api/chat/one',
      service: 'business',
      params: normalized,
      fromJson: (json) => Chats.fromJson(_unwrapChatSession(json)),
    );
  }

  Future<Result<dynamic>> readChat(Map<String, dynamic> data) {
    return _http.post('/api/chat/read',
        service: 'business', data: _normalizeChatCommand(data));
  }

  Future<Result<Chats>> createChat(Map<String, dynamic> data) {
    return _http.post<Chats>('/api/chat/create',
        service: 'business',
        data: _normalizeChatCommand(data),
        fromJson: (json) {
          final chat = Chats.fromJson(_unwrapChatSession(json));
          if (chat.chatId.isEmpty) {
            throw FormatException('服务端返回的会话缺少 chatId');
          }
          return chat;
        });
  }

  /// 更新会话设置（置顶、免打扰），与后端 POST /api/chat/update 对齐
  Future<Result<Chats>> updateChatSettings(Map<String, dynamic> data) {
    return _http.post<Chats>(
      '/api/chat/update',
      service: 'business',
      data: _normalizeChatCommand(data),
      fromJson: (json) => Chats.fromJson(_unwrapChatSession(json)),
    );
  }

  /// 清空会话未读并推进已读游标（用户侧清空，不删服务端消息存档）
  Future<Result<void>> clearChatHistory(Map<String, dynamic> data) {
    return _http.post<void>(
      '/api/chat/clear',
      service: 'business',
      data: _normalizeChatCommand(data),
    );
  }

  static Map<String, dynamic> _normalizeChatCommand(Map<String, dynamic> data) {
    final payload = Map<String, dynamic>.from(data);
    for (final key in ['fromId', 'toId', 'sessionId', 'sequence']) {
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
      '/api/message/single',
      service: 'message',
      data: {'message': message},
      fromJson: (json) => IMessage.fromPayload(json),
    );
  }

  Future<Result<IMessage>> sendGroupMessage(Map<String, dynamic> message) {
    return _http.post<IMessage>(
      '/api/message/group',
      service: 'message',
      data: {'message': message},
      fromJson: (json) => IMessage.fromPayload(json),
    );
  }

  Future<Result<dynamic>> recallMessage(Map<String, dynamic> data) {
    return _http.post('/api/message/recall',
        service: 'message', data: data);
  }

  Future<Result<List<IMessage>>> getSingleMessageList(
      Map<String, dynamic> data) {
    return _http.post<List<IMessage>>('/api/message/single/list',
        service: 'message',
        data: data,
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
    return _http.post<List<IMessage>>('/api/message/group/list',
        service: 'message',
        data: data,
        fromJson: (json) => ApiResponse.parseList(
              json,
              (item) => IMessage.fromRecordVo(
                item,
                chatMessageType: MessageType.groupMessage.code,
              ),
            ));
  }

  Future<Result<dynamic>> replayOfflineMessages(Map<String, dynamic> data) {
    return _http.post('/api/message/offline/replay',
        service: 'message', data: data);
  }

  Future<Result<dynamic>> acknowledgeMessage(Map<String, dynamic> data) {
    return _http.post('/api/message/ack', service: 'message', data: data);
  }

  Future<Result<dynamic>> sendVideoMessage(Map<String, dynamic> message) {
    return _http.post('/api/message/media/video',
        service: 'message', data: {'message': message});
  }

  // ========================================
  // 钱包 / 支付相关 API (Gateway: /wallet/** → im-wallet)
  // ========================================

  Future<Result<WalletVo>> createWallet(Map<String, dynamic> data) {
    return _http.post<WalletVo>(
      '/api/wallet/create',
      service: 'wallet',
      data: data,
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<WalletVo>> createUserWallet(String userId) {
    return _http.post<WalletVo>(
      '/api/wallet/user/$userId/create',
      service: 'wallet',
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<WalletVo>> getWalletByAddress(String address) {
    return _http.get<WalletVo>(
      '/api/wallet/$address',
      service: 'wallet',
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<WalletVo>> getWalletByUser(String userId) {
    return _http.get<WalletVo>(
      '/api/wallet/user/$userId',
      service: 'wallet',
      fromJson: (json) => WalletVo.fromJson(json),
    );
  }

  Future<Result<List<TransactionVo>>> getTransactionsByAddress(
    String address,
    Map<String, dynamic> params,
  ) {
    return _http.get<List<TransactionVo>>(
      '/api/wallet/$address/history',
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
      '/api/wallet/user/$userId/history',
      service: 'wallet',
      params: params,
      fromJson: (json) =>
          ApiResponse.parseList(json, TransactionVo.fromJson),
    );
  }

  Future<Result<FeeVo>> fee() {
    return _http.get<FeeVo>(
      '/api/payment/fee',
      service: 'wallet',
      fromJson: (json) => FeeVo.fromJson(json),
    );
  }

  Future<Result<dynamic>> pay(Map<String, dynamic> data) {
    return _http.post('/api/payment/pay', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> transfer(Map<String, dynamic> data) {
    return _http.post('/api/payment/transfer', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> confirmPayment(Map<String, dynamic> data) {
    return _http.post('/api/payment/confirm', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> returnPayment(Map<String, dynamic> data) {
    return _http.post('/api/payment/return', service: 'wallet', data: data);
  }

  Future<Result<dynamic>> cancelPayment(Map<String, dynamic> data) {
    return _http.post('/api/payment/cancel', service: 'wallet', data: data);
  }

  // ========================================
  // 文件相关 API (Gateway: /oss/** → im-oss)
  // ========================================

  Future<Result<Map<String, dynamic>>> uploadImage(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/media/image/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  Future<Result<Map<String, dynamic>>> uploadAvatar(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/media/avatar/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  Future<Result<Map<String, dynamic>>> uploadFile(
      String identifier, dio.FormData data) {
    return _http.post<Map<String, dynamic>>(
        '/api/file/upload?identifier=$identifier',
        service: 'oss',
        data: data);
  }

  // ========================================
  // WebRTC 相关 API
  // ========================================

  Future<RTCSessionDescription> webRtcHandshake(
    String baseUrl,
    String webrtcUrl,
    String sdp, {
    String type = 'play',
  }) async {
    final url = type == 'publish'
        ? '$baseUrl/rtc/v1/publish/'
        : '$baseUrl/rtc/v1/play/';
    final data = {
      'api': url,
      'streamurl': webrtcUrl,
      'sdp': sdp,
      'tid': '2b45a06',
    };

    final response = await _http.post<Map<String, dynamic>>(
      url,
      data: data,
      options: dio.Options(
        headers: {
          'Content-Type': 'application/json',
          'Connection': 'close',
        },
        responseType: dio.ResponseType.json,
      ),
    );

    if (response.isSuccess && response.data != null) {
      final o = response.data!;
      if (o['code'] == 0 && o.containsKey('sdp')) {
        return RTCSessionDescription(o['sdp'], 'answer');
      }
      if (o['code'] == 400) {
        throw BusinessException('当前已有人在推流', code: 400);
      }
      throw BusinessException('WebRTC handshake failed: ${response.message}');
    } else {
      throw NetworkException('请求推流服务器信令验证失败', code: response.code);
    }
  }

  Future<void> sendCallMessage(Map<String, Object> map) async {}
}
