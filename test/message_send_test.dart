import 'package:flutter_im/app/models/message_receive.dart';
import 'package:flutter_im/app/models/message_status.dart';
import 'package:flutter_im/constants/app_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildRequest —— @提及必须真的发出去', () {
    // 后端 IMessage 上有 mentionedUserIds / mentionAll 两个字段，此前**根本没传**：
    // 输入框的 @ 面板看着能用，服务端却收不到任何提及信息 → @某人不产生提醒，
    // @全体也绕不过群成员策略里的「可@全体」校验（那个开关等于白配）。
    test('群聊：带上 mentionedUserIds', () {
      final req = IMessage.buildRequest(
        fromId: '1',
        targetId: 'g-1',
        messageType: MessageType.groupMessage.code,
        body: const TextMessageBody(text: '@张三 在吗'),
        contentType: MessageContentType.text.code,
        mentionedUserIds: ['2', '3'],
      );

      expect((req['messageBody'] as Map)['mentionedUserIds'], ['2', '3']);
      expect(req.containsKey('mentionedUserIds'), isFalse);
      expect(req['groupId'], 'g-1');
      expect(req.containsKey('toId'), isFalse);
    });

    test('群聊：@全体', () {
      final req = IMessage.buildRequest(
        fromId: '1',
        targetId: 'g-1',
        messageType: MessageType.groupMessage.code,
        body: const TextMessageBody(text: '@所有人 通知'),
        contentType: MessageContentType.text.code,
        mentionAll: true,
      );

      expect((req['messageBody'] as Map)['mentionAll'], isTrue);
      expect(req.containsKey('mentionAll'), isFalse);
    });

    test('单聊不带提及字段（带上只是噪音）', () {
      final req = IMessage.buildRequest(
        fromId: '1',
        targetId: '2',
        messageType: MessageType.singleMessage.code,
        body: const TextMessageBody(text: 'hi'),
        contentType: MessageContentType.text.code,
        mentionedUserIds: ['3'],
        mentionAll: true,
      );

      expect(req.containsKey('mentionedUserIds'), isFalse);
      expect(req.containsKey('mentionAll'), isFalse);
      expect(req['toId'], '2');
    });

    test('没有提及时不带这两个字段', () {
      final req = IMessage.buildRequest(
        fromId: '1',
        targetId: 'g-1',
        messageType: MessageType.groupMessage.code,
        body: const TextMessageBody(text: 'hi'),
        contentType: MessageContentType.text.code,
      );

      expect(req.containsKey('mentionedUserIds'), isFalse);
      expect(req.containsKey('mentionAll'), isFalse);
    });

    test('引用信息嵌入 messageBody（对齐 ContentMessageBody）', () {
      final req = IMessage.buildRequest(
        fromId: '1',
        targetId: '2',
        messageType: MessageType.singleMessage.code,
        body: const TextMessageBody(text: 'reply'),
        contentType: MessageContentType.text.code,
        replyMessage: const ReplyMessageInfo(
          messageId: 'origin-1',
          fromId: '2',
          previewText: 'original',
          messageContentType: 1,
        ),
      );

      final body = req['messageBody'] as Map<String, dynamic>;
      expect(body['replyMessage']['messageId'], 'origin-1');
      expect(req.containsKey('replyMessage'), isFalse);
    });

    test('重发时沿用原来的 tempId 与时间戳（不能当成一条新消息）', () {
      final req = IMessage.buildRequest(
        fromId: '1',
        targetId: '2',
        messageType: MessageType.singleMessage.code,
        body: const TextMessageBody(text: 'hi'),
        contentType: MessageContentType.text.code,
        messageTempId: 'temp-42',
        messageTime: 1000,
      );

      expect(req['messageTempId'], 'temp-42');
      expect(req['messageTime'], 1000);
    });

    test('tempId 唯一（同一毫秒内连发多条也不能撞）', () {
      final ids = List.generate(50, (_) => IMessage.newTempId('1'));
      expect(ids.toSet().length, 50);
    });
  });

  group('MessageSendStatus', () {
    test('落库编码与枚举一一对应', () {
      expect(MessageSendStatus.sending.code, 0);
      expect(MessageSendStatus.sent.code, 1);
      expect(MessageSendStatus.failed.code, 2);
    });

    test('未知/缺失编码一律按「已发送」解释', () {
      // 服务端下发的消息没有这个字段，历史数据也没有——它们都是已经发出去的
      expect(MessageSendStatus.fromCode(null), MessageSendStatus.sent);
      expect(MessageSendStatus.fromCode(99), MessageSendStatus.sent);
      expect(MessageSendStatus.fromCode(1), MessageSendStatus.sent);
    });

    test('往返编码', () {
      for (final status in MessageSendStatus.values) {
        expect(MessageSendStatus.fromCode(status.code), status);
      }
    });
  });

  group('IMessage.copyWith —— 推进发送状态', () {
    final pending = IMessage(
      fromId: '1',
      toId: '2',
      messageId: 'temp-1',
      messageTempId: 'temp-1',
      messageContentType: MessageContentType.text.code,
      messageBody: const TextMessageBody(text: 'hi'),
      messageTime: 1000,
      readStatus: 1,
      sequence: 0,
      messageType: MessageType.singleMessage.code,
      sendStatus: MessageSendStatus.sending,
    );

    test('失败：只换状态，其余原样保留（重发要靠这些字段）', () {
      final failed = pending.copyWith(sendStatus: MessageSendStatus.failed);

      expect(failed.sendStatus, MessageSendStatus.failed);
      expect(failed.messageId, 'temp-1');
      expect(failed.messageTempId, 'temp-1');
      expect(failed.messageTime, 1000);
      expect((failed.messageBody as TextMessageBody).text, 'hi');
    });

    test('成功：换成服务端的正式 messageId 与 sequence', () {
      final sent = pending.copyWith(
        messageId: 'server-99',
        sequence: 42,
        sendStatus: MessageSendStatus.sent,
      );

      expect(sent.messageId, 'server-99');
      expect(sent.sequence, 42);
      expect(sent.sendStatus, MessageSendStatus.sent);
      // tempId 保留，便于与本地那条临时记录关联
      expect(sent.messageTempId, 'temp-1');
    });
  });
}
