import 'package:flutter_im/app/models/message_receive.dart';
import 'package:flutter_im/constants/app_message.dart';
import 'package:flutter_test/flutter_test.dart';

IMessage _parse(int contentType, Map<String, dynamic> body) {
  return IMessage.fromPayload({
    'fromId': '1',
    'toId': '2',
    'messageId': 'm-1',
    'messageType': MessageType.singleMessage.code,
    'messageContentType': contentType,
    'messageTime': 1000,
    'sequence': 1,
    'messageBody': body,
  });
}

void main() {
  group('消息体多态解析（与后端 @JsonSubTypes 注册表逐码对齐）', () {
    test('130 贴纸解析为 StickerMessageBody，读 url 而非 path', () {
      // 后端 StickerMessageBody 是 {id,url,name}；此前被当 ImageMessageBody（读 path）解析，
      // 拿到 null 后回退成文本气泡 → 表现为「收到一条空白消息」。
      final message = _parse(MessageContentType.sticker.code, {
        'id': 's-9',
        'url': 'http://oss/sticker.png',
        'name': '笑哭',
      });

      final body = StickerMessageBody.fromMessageBody(message.messageBody);
      expect(body, isNotNull);
      expect(body!.id, 's-9');
      expect(body.url, 'http://oss/sticker.png');
      expect(body.name, '笑哭');

      // 不能再被解析成图片体
      expect(ImageMessageBody.fromMessageBody(message.messageBody), isNull);
    });

    test('600 通话记录解析为 CallRecordMessageBody', () {
      final message = _parse(MessageContentType.callRecord.code, {
        'roomId': 'p2p-1-2',
        'callMediaType': 1,
        'callResult': 2,
        'durationSec': 0,
        'initiatorId': '1',
      });

      final body = CallRecordMessageBody.fromMessageBody(message.messageBody);
      expect(body, isNotNull);
      expect(body!.roomId, 'p2p-1-2');
      expect(body.callMediaType, CallMediaType.video.code);
      expect(body.callResult, CallResult.rejected.code);
      expect(body.initiatorId, '1');
    });

    test('459 合并消息解析为 MergeMessageBody', () {
      final message = _parse(MessageContentType.mergeMessage.code, {
        'messages': [
          {'messageId': 'a'},
          {'messageId': 'b'},
        ],
      });

      final body = MergeMessageBody.fromMessageBody(message.messageBody);
      expect(body, isNotNull);
      expect(body!.messages.length, 2);
      expect(body.messages.first['messageId'], 'a');
    });

    test('100 图片仍解析为 ImageMessageBody（读 path）', () {
      final message = _parse(MessageContentType.image.code, {
        'path': 'http://oss/a.png',
        'name': 'a.png',
        'size': 123,
      });

      final body = ImageMessageBody.fromMessageBody(message.messageBody);
      expect(body?.path, 'http://oss/a.png');
      expect(body?.size, 123);
    });

    test('120 语音解析为 AudioMessageBody（带时长）', () {
      final message = _parse(MessageContentType.audio.code, {
        'path': 'http://oss/a.mp3',
        'duration': 7,
        'size': 456,
      });

      final body = AudioMessageBody.fromMessageBody(message.messageBody);
      expect(body?.path, 'http://oss/a.mp3');
      expect(body?.duration, 7);
    });
  });
}
