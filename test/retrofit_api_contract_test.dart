import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_im/app/api/im_account_api.dart';
import 'package:flutter_im/app/api/im_ai_api.dart';
import 'package:flutter_im/app/api/im_auth_api.dart';
import 'package:flutter_im/app/api/im_chat_api.dart';
import 'package:flutter_im/app/api/im_device_api.dart';
import 'package:flutter_im/app/api/im_file_api.dart';
import 'package:flutter_im/app/api/im_friend_api.dart';
import 'package:flutter_im/app/api/im_group_api.dart';
import 'package:flutter_im/app/api/im_lbs_api.dart';
import 'package:flutter_im/app/api/im_message_api.dart';
import 'package:flutter_im/app/api/im_platform_api.dart';
import 'package:flutter_im/app/api/im_push_api.dart';
import 'package:flutter_im/app/api/im_release_api.dart';
import 'package:flutter_im/app/api/im_sticker_api.dart';
import 'package:flutter_im/app/api/im_translation_api.dart';
import 'package:flutter_im/app/api/im_wallet_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late List<RequestOptions> requests;

  setUp(() {
    requests = [];
    dio = Dio()
      ..interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: const {'code': 200, 'message': 'success', 'data': null},
          ));
        },
      ));
  });

  test('push API 使用独立网关前缀与正确 HTTP 方法', () async {
    final api = ImPushApi(dio, baseUrl: 'https://api.example/push');
    await api.register({'deviceId': 'device-1'});
    await api.unregister('device-1', 'FCM');

    expect(requests[0].method, 'POST');
    expect(requests[0].uri.path, '/push/api/v1/push/devices/register');
    expect(requests[1].method, 'DELETE');
    expect(requests[1].uri.path, '/push/api/v1/push/devices/unregister');
    expect(requests[1].queryParameters, containsPair('deviceId', 'device-1'));
    expect(requests[1].queryParameters, containsPair('channel', 'FCM'));
  });

  test('LBS API 的坐标字段、附近查询与网关路径保持一致', () async {
    final api = ImLbsApi(dio, baseUrl: 'https://api.example/lbs');
    await api.reportLocation({'latitude': 3.14, 'longitude': 101.69});
    await api.nearby({'radius': 5000.0, 'limit': 20, 'page': 1});

    expect(requests[0].uri.path, '/lbs/api/v1/lbs/location');
    expect(requests[0].data, containsPair('latitude', 3.14));
    expect(requests[1].uri.path, '/lbs/api/v1/lbs/nearby');
    expect(requests[1].data, containsPair('radius', 5000.0));
  });

  test('OCR 使用网关真实前缀 /plat，并由 Dio 编码图片 URL', () async {
    final api = ImPlatformApi(dio, baseUrl: 'https://api.example/plat');
    const imageUrl = 'https://cdn.example/image a.png?x=1&y=2';
    await api.recognizeImageUrl(imageUrl);

    expect(requests.single.method, 'GET');
    expect(requests.single.uri.path, '/plat/api/v1/ocr/url');
    expect(requests.single.queryParameters, containsPair('url', imageUrl));
  });

  test('账号、AI、翻译 API 不回退到手写路径', () async {
    await ImAccountApi(dio, baseUrl: 'https://api.example/auth')
        .changePassword({'oldPassword': 'encrypted'});
    await ImUserApi(dio, baseUrl: 'https://api.example/business')
        .deleteCurrentUser();
    await ImAiApi(dio, baseUrl: 'https://api.example/ai').ask('hello');
    await ImTranslationApi(dio, baseUrl: 'https://api.example/translation')
        .translate({'messageId': '1'});

    expect(
      requests.map((request) => '${request.method} ${request.uri.path}'),
      [
        'PUT /auth/api/v1/auth/password',
        'DELETE /business/api/v1/user/delete',
        'GET /ai/api/v1/ai/chat/ask',
        'POST /translation/api/v1/translations/translate',
      ],
    );
  });

  test('Release API 使用 system 网关前缀、查询参数与稳定安装标识', () async {
    final api = ImReleaseApi(dio, baseUrl: 'https://api.example/system');
    await api.latest(
      'lucky-mobile',
      '1.2.3',
      12,
      'android',
      'arm64-v8a',
      'apk',
      'internal',
      'stable',
      'install-1',
    );

    final request = requests.single;
    expect(request.method, 'GET');
    expect(request.uri.path, '/system/api/v1/releases/lucky-mobile/latest');
    expect(request.queryParameters, containsPair('currentVersion', '1.2.3'));
    expect(request.queryParameters, containsPair('currentBuildNumber', 12));
    expect(request.queryParameters, containsPair('channel', 'stable'));
    expect(request.headers, containsPair('X-Release-Device-Id', 'install-1'));
  });

  test('认证 API 保留 refresh token 专用头和 skipAuth 语义', () async {
    final api = ImAuthApi(dio, baseUrl: 'https://api.example/auth');
    await api.login({'phone': '10086'});
    await api.refreshToken('refresh-1', 'refresh-1');
    await api.sendSms({'phone': '10086', 'challengeId': 'challenge-1'});

    expect(requests[0].method, 'POST');
    expect(requests[0].uri.path, '/auth/api/v1/auth/login');
    expect(requests[1].method, 'GET');
    expect(requests[1].uri.path, '/auth/api/v1/auth/refresh/token');
    expect(
      requests[1].queryParameters,
      containsPair('refreshToken', 'refresh-1'),
    );
    expect(
      requests[1].headers,
      containsPair('X-Refresh-Token', 'refresh-1'),
    );
    expect(requests[1].extra, containsPair('skipAuth', true));
    expect(requests[2].queryParameters, containsPair('phone', '10086'));
  });

  test('好友、群、设备和会话 API 全部使用 business 网关前缀', () async {
    await ImFriendApi(dio, baseUrl: 'https://api.example/business')
        .contacts({'pageNo': 1});
    await ImGroupApi(dio, baseUrl: 'https://api.example/business')
        .members({'groupId': '1'});
    await ImDeviceApi(dio, baseUrl: 'https://api.example/business')
        .logout({'deviceId': 'device-1'});
    await ImChatApi(dio, baseUrl: 'https://api.example/business')
        .chat({'ownerId': 1, 'toId': 2});

    expect(
      requests.map((request) => '${request.method} ${request.uri.path}'),
      [
        'GET /business/api/v1/relationship/contacts/list',
        'POST /business/api/v1/group/member',
        'POST /business/api/v1/device/logout',
        'GET /business/api/v1/chat/one',
      ],
    );
    expect(requests[0].queryParameters, containsPair('pageNo', 1));
    expect(requests[1].data, containsPair('groupId', '1'));
  });

  test('消息 API 保留嵌套 message body 与离线补发设备参数', () async {
    final api = ImMessageApi(dio, baseUrl: 'https://api.example/message');
    await api.sendSingle({
      'message': {'messageId': '1'},
    });
    await api.replayOffline('android');

    expect(requests[0].uri.path, '/message/api/v1/message/single');
    expect(requests[0].data['message'], containsPair('messageId', '1'));
    expect(requests[1].uri.path, '/message/api/v1/message/offline/replay');
    expect(
      requests[1].queryParameters,
      containsPair('deviceType', 'android'),
    );
  });

  test('钱包、OSS 和表情 API 正确编码 path/query/FormData', () async {
    await ImWalletApi(dio, baseUrl: 'https://api.example/wallet')
        .transactionsByUser('user 1', {'pageNo': 1});

    final formData = FormData.fromMap({'file': 'content'});
    await ImFileApi(dio, baseUrl: 'https://api.example/oss')
        .uploadFile('sha 256', formData);

    await ImStickerApi(dio, baseUrl: 'https://api.example/business')
        .collectPack('pack 1', '1001');

    expect(
      requests[0].uri.path,
      '/wallet/api/v1/wallet/user/user%201/history',
    );
    expect(requests[0].queryParameters, containsPair('pageNo', 1));
    expect(requests[1].uri.path, '/oss/api/v1/file/upload');
    expect(requests[1].queryParameters, containsPair('identifier', 'sha 256'));
    expect(identical(requests[1].data, formData), isTrue);
    expect(
      requests[2].uri.path,
      '/business/api/v1/sticker/pack/pack%201/collect',
    );
    expect(requests[2].queryParameters, containsPair('userId', '1001'));
  });

  test('所有 Retrofit 声明都有生成产物，ApiService 不再手写请求', () {
    final apiDirectory = Directory('lib/app/api');
    final declarations = apiDirectory
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('_api.dart'))
        .where((file) => file.readAsStringSync().contains('@RestApi'))
        .toList();

    expect(declarations, isNotEmpty);
    for (final declaration in declarations) {
      final generatedPath = declaration.path.replaceFirst('.dart', '.g.dart');
      expect(
        File(generatedPath).existsSync(),
        isTrue,
        reason: '缺少生成文件: $generatedPath',
      );
    }

    final serviceSource =
        File('lib/app/api/api_service.dart').readAsStringSync();
    expect(
      RegExp(r'_http\.(get|post|put|delete|request)\b').hasMatch(serviceSource),
      isFalse,
    );
  });
}
