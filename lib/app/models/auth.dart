/// 登录请求模型
class LoginRequest {
  final String username;
  final String password;
  final String? deviceId;
  final String? deviceType;

  LoginRequest({
    required this.username,
    required this.password,
    this.deviceId,
    this.deviceType,
  });

  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'password': password,
      if (deviceId != null) 'deviceId': deviceId,
      if (deviceType != null) 'deviceType': deviceType,
    };
  }
}

/// 登录响应模型
class LoginResponse {
  final String accessToken;
  final String? refreshToken;
  final String userId;
  final int? accessExpiration;
  final int? refreshExpiration;
  final String? tokenType;
  final String? version;
  final String? region;
  final String? wsEndpoint;
  final List<String> wsFallbackEndpoints;

  /// 客户端可见配置（与后端 LoginVo.clientConfig 对齐）：im_config 中 scope∈{CLIENT,BOTH}
  /// 的键值（value 均为裸串，按需解析成 bool/int）；平台专用配置绝不出现于此。
  final Map<String, String> clientConfig;

  /// 异地/新设备登录挑战（与后端 LoginVo 对齐）：
  /// needVerify=true 时本响应不含令牌，须凭 [verifyTicket] 走短信二次验证补签。
  final bool needVerify;
  final String? verifyTicket;
  final String? verifyReason;
  final String? maskedMobile;

  LoginResponse({
    required this.accessToken,
    required this.userId,
    this.refreshToken,
    this.accessExpiration,
    this.refreshExpiration,
    this.tokenType,
    this.version,
    this.region,
    this.wsEndpoint,
    this.wsFallbackEndpoints = const [],
    this.clientConfig = const <String, String>{},
    this.needVerify = false,
    this.verifyTicket,
    this.verifyReason,
    this.maskedMobile,
  });

  factory LoginResponse.fromJson(Map<String, dynamic> json) {
    return LoginResponse(
      accessToken: json['accessToken']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      refreshToken: json['refreshToken']?.toString() ?? '',
      needVerify: json['needVerify'] == true,
      verifyTicket: json['verifyTicket']?.toString(),
      verifyReason: json['verifyReason']?.toString(),
      maskedMobile: json['maskedMobile']?.toString(),
      accessExpiration: json['accessExpiration'] is int
          ? json['accessExpiration']
          : (json['accessExpiration'] != null
              ? int.tryParse(json['accessExpiration'].toString())
              : null),
      refreshExpiration: json['refreshExpiration'] is int
          ? json['refreshExpiration']
          : (json['refreshExpiration'] != null
              ? int.tryParse(json['refreshExpiration'].toString())
              : null),
      tokenType: json['tokenType']?.toString(),
      version: json['version']?.toString(),
      region: json['region']?.toString(),
      wsEndpoint: json['wsEndpoint']?.toString(),
      wsFallbackEndpoints: json['wsFallbackEndpoints'] is List
          ? (json['wsFallbackEndpoints'] as List)
              .map((value) => value.toString())
              .toList(growable: false)
          : const [],
      clientConfig: json['clientConfig'] is Map
          ? (json['clientConfig'] as Map).map(
              (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
            )
          : const <String, String>{},
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'accessToken': accessToken,
      'userId': userId,
      'refreshToken': refreshToken,
      'accessExpiration': accessExpiration,
      'refreshExpiration': refreshExpiration,
      'tokenType': tokenType,
      'version': version,
      'region': region,
      'wsEndpoint': wsEndpoint,
      'wsFallbackEndpoints': wsFallbackEndpoints,
      'clientConfig': clientConfig,
    };
  }

  /// 新登录契约的完整 WebSocket 路由。
  List<String> requireWebSocketEndpoints() {
    final primary = _validWebSocketEndpoint(wsEndpoint);
    if (primary == null) {
      throw const FormatException('登录响应缺少有效的 wsEndpoint');
    }
    final ordered = <String>[primary];
    for (final value in wsFallbackEndpoints) {
      final endpoint = _validWebSocketEndpoint(value);
      if (endpoint != null && !ordered.contains(endpoint)) {
        ordered.add(endpoint);
      }
    }
    return ordered;
  }

  static String? _validWebSocketEndpoint(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        (uri.scheme != 'ws' && uri.scheme != 'wss') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.query.isNotEmpty ||
        uri.fragment.isNotEmpty) {
      return null;
    }
    return uri.toString();
  }
}

/// 注册请求模型
class RegisterRequest {
  final String username;
  final String password;
  final String? phone;
  final String? email;
  final String? verificationCode;

  RegisterRequest({
    required this.username,
    required this.password,
    this.phone,
    this.email,
    this.verificationCode,
  });

  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'password': password,
      if (phone != null) 'phone': phone,
      if (email != null) 'email': email,
      if (verificationCode != null) 'verificationCode': verificationCode,
    };
  }
}

/// 滑动验证码 challenge，对应后端 `SliderCaptchaChallengeVo`
///
/// 由 `GET /api/auth/slider/challenge?phone=` 签发，短 TTL（默认 2 分钟）且一次性消费，
/// 是发送短信验证码的前置凭据。[token] 同时是轨迹签名的 HMAC 密钥。
class SliderCaptchaChallenge {
  final String challengeId;
  final String token;
  final int expireAt;

  const SliderCaptchaChallenge({
    required this.challengeId,
    required this.token,
    required this.expireAt,
  });

  factory SliderCaptchaChallenge.fromJson(Map<String, dynamic> json) {
    return SliderCaptchaChallenge(
      challengeId: json['challengeId']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
      expireAt: json['expireAt'] is int
          ? json['expireAt'] as int
          : int.tryParse(json['expireAt']?.toString() ?? '') ?? 0,
    );
  }

  bool get isValid => challengeId.isNotEmpty && token.isNotEmpty;
}

/// 二维码响应模型，对应后端 `QRCodeVo`
///
/// 注意 [code] 是二维码凭证 ID（字符串），不是 HTTP 状态码——它在 `Result.data` 内层，
/// 与外层 Result 信封的 `code` 无关。
class QRCodeResponse {
  final String code;
  final String status;
  final String? imageBase64;
  final int expireAt;
  final String? message;
  final Map<String, dynamic>? extra;

  QRCodeResponse({
    required this.code,
    required this.status,
    this.imageBase64,
    required this.expireAt,
    this.message,
    this.extra,
  });

  factory QRCodeResponse.fromJson(Map<String, dynamic> json) {
    return QRCodeResponse(
      code: json['code']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      imageBase64: json['imageBase64']?.toString(),
      expireAt: json['expireAt'] is int
          ? json['expireAt']
          : int.tryParse(json['expireAt']?.toString() ?? '0') ?? 0,
      message: json['message']?.toString(),
      extra: json['extra'] as Map<String, dynamic>?,
    );
  }

  /// 二维码当前状态（解析失败落 [QRCodeStatus.unknown]）
  QRCodeStatus get statusEnum => QRCodeStatus.fromCode(status);

  Map<String, dynamic> toJson() {
    return {
      'code': code,
      'status': status,
      'imageBase64': imageBase64,
      'expireAt': expireAt,
      'message': message,
      'extra': extra,
    };
  }
}

/// 二维码状态响应（与 [QRCodeResponse] 同一后端 VO，仅取状态位）
class QRCodeStatusResponse {
  final String status;

  QRCodeStatusResponse({
    required this.status,
  });

  factory QRCodeStatusResponse.fromJson(Map<String, dynamic> json) {
    return QRCodeStatusResponse(
      status: json['status']?.toString() ?? '',
    );
  }

  QRCodeStatus get statusEnum => QRCodeStatus.fromCode(status);

  Map<String, dynamic> toJson() {
    return {
      'status': status,
    };
  }
}

/// 二维码状态枚举
///
/// 取值即后端 `IMConstant.QRCODE_*` 常量（**大写**），状态流转 PENDING → AUTHORIZED。
/// 移动端扫码后服务端直接置 AUTHORIZED（不经 SCANNED 中间态）。字符串必须逐字对齐，
/// 否则扫码授权的结果判定会永远落空。
enum QRCodeStatus {
  pending('PENDING', '待扫码'),
  scanned('SCANNED', '已扫码'),
  authorized('AUTHORIZED', '已授权'),
  expired('EXPIRED', '已过期'),
  invalid('INVALID', '无效'),
  error('ERROR', '异常'),
  unknown('', '未知状态');

  final String code;
  final String description;

  const QRCodeStatus(this.code, this.description);

  static QRCodeStatus fromCode(String? code) {
    if (code == null || code.isEmpty) return QRCodeStatus.unknown;
    final normalized = code.toUpperCase();
    return QRCodeStatus.values.firstWhere(
      (status) => status.code == normalized,
      orElse: () => QRCodeStatus.unknown,
    );
  }
}
