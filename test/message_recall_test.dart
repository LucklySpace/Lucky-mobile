import 'package:flutter_im/app/models/chats.dart';
import 'package:flutter_im/app/models/message_receive.dart';
import 'package:flutter_im/app/services/message_recall.dart';
import 'package:flutter_im/constants/app_message.dart';
import 'package:flutter_test/flutter_test.dart';

IMessage _message({
  required String fromId,
  String? toId,
  String? groupId,
  required int messageType,
  String messageId = 'm-1',
}) {
  return IMessage(
    fromId: fromId,
    messageId: messageId,
    messageContentType: MessageContentType.text.code,
    messageTime: 1000,
    readStatus: 0,
    sequence: 1,
    toId: toId,
    groupId: groupId,
    messageType: messageType,
  );
}

Chats _chat({required String toId, required int chatType}) {
  return Chats(
    id: '1',
    chatId: 'c-1',
    ownerId: 'me',
    toId: toId,
    chatType: chatType,
    isMute: 0,
    isTop: 0,
    sequence: 0,
    name: '',
    avatar: '',
    unread: 0,
    messageTime: 0,
  );
}

void main() {
  group('MessageRecall.buildActionPayload', () {
    test('messageType 固定为 1006，而不是原消息的 1000/1001', () {
      // 后端 validateMessageAction 要求 messageType == MESSAGE_OPERATION(1006)，
      // 传原消息的信封码会被直接拒绝（"消息操作 messageType 必须为 1006"）。
      final payload = MessageRecall.buildActionPayload(
        message: _message(
          fromId: 'me',
          toId: 'friend',
          messageType: MessageType.singleMessage.code,
        ),
        operatorId: 'me',
        now: 5000,
      );

      expect(payload['messageType'], MessageType.messageOperation.code);
      expect(payload['messageType'], 1006);
      expect(
        payload['messageContentType'],
        MessageContentType.recallMessage.code,
      );
    });

    test('单聊：自己发的消息 → toId 取对端', () {
      final payload = MessageRecall.buildActionPayload(
        message: _message(
          fromId: 'me',
          toId: 'friend',
          messageType: MessageType.singleMessage.code,
        ),
        operatorId: 'me',
        now: 5000,
      );

      expect(payload['toId'], 'friend');
      expect(payload.containsKey('groupId'), isFalse);
    });

    test('单聊：撤回收到的消息 → toId 取原发送者（不能是自己）', () {
      final payload = MessageRecall.buildActionPayload(
        message: _message(
          fromId: 'friend',
          toId: 'me',
          messageType: MessageType.singleMessage.code,
        ),
        operatorId: 'me',
        now: 5000,
      );

      expect(payload['toId'], 'friend');
    });

    test('群聊：带 groupId，不带 toId', () {
      final payload = MessageRecall.buildActionPayload(
        message: _message(
          fromId: 'me',
          groupId: 'g-9',
          messageType: MessageType.groupMessage.code,
        ),
        operatorId: 'me',
        now: 5000,
      );

      expect(payload['groupId'], 'g-9');
      expect(payload.containsKey('toId'), isFalse);
    });

    test('消息缺路由字段时回退当前会话补全（群）', () {
      final payload = MessageRecall.buildActionPayload(
        message: _message(
          fromId: 'me',
          messageType: MessageType.groupMessage.code,
        ),
        operatorId: 'me',
        chat: _chat(toId: 'g-7', chatType: MessageType.groupMessage.code),
        now: 5000,
      );

      expect(payload['groupId'], 'g-7');
    });

    test('消息体带被撤回的 messageId 与操作人', () {
      final payload = MessageRecall.buildActionPayload(
        message: _message(
          fromId: 'me',
          toId: 'friend',
          messageType: MessageType.singleMessage.code,
          messageId: 'target-42',
        ),
        operatorId: 'me',
        now: 5000,
      );

      final body = payload['messageBody'] as Map<String, dynamic>;
      expect(body['messageId'], 'target-42');
      expect(body['operatorId'], 'me');
      expect(body['recallTime'], 5000);
    });

    test('无法确定撤回目标时抛错，而不是发一个必定 400 的请求', () {
      expect(
        () => MessageRecall.buildActionPayload(
          message: _message(
            fromId: 'me',
            messageType: MessageType.groupMessage.code,
          ),
          operatorId: 'me',
        ),
        throwsArgumentError,
      );
    });

    test('缺 messageId 时抛错', () {
      expect(
        () => MessageRecall.buildActionPayload(
          message: _message(
            fromId: 'me',
            toId: 'friend',
            messageType: MessageType.singleMessage.code,
            messageId: '',
          ),
          operatorId: 'me',
        ),
        throwsArgumentError,
      );
    });
  });
}
