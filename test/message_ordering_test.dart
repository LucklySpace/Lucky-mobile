import 'package:flutter_im/app/models/message_receive.dart';
import 'package:flutter_im/app/models/single_message.dart';
import 'package:flutter_im/app/services/message_ordering.dart';
import 'package:flutter_test/flutter_test.dart';

/// 造一条已定序的服务端消息。
IMessage _msg({
  required String messageId,
  required int sequence,
  required int messageTime,
}) {
  return IMessage(
    fromId: 'u1',
    messageId: messageId,
    messageContentType: 1,
    messageTime: messageTime,
    readStatus: 0,
    sequence: sequence,
    messageType: 1,
  );
}

/// 造一条本端乐观消息（服务端还没发号 → 哨兵 sequence）。
IMessage _pending({required String messageId, required int messageTime}) => _msg(
      messageId: messageId,
      sequence: MessageOrdering.pendingSequenceFor(messageTime),
      messageTime: messageTime,
    );

/// 会话内排序的口径锁定。
///
/// 顺序的真相是服务端按会话发的 `sequence`，不是 `messageTime`——后者混用了设备时钟
/// （本端乐观消息）与服务端时钟，是移动端与桌面端顺序对不上的根因。
void main() {
  group('MessageOrdering 会话内排序', () {
    test('已定序消息按 sequence，而非 messageTime', () {
      // 设备时钟快于服务端：seq 小的反而 messageTime 大。按时间排会颠倒，按 sequence 才对。
      final earlier = _msg(messageId: 'a', sequence: 1, messageTime: 9000);
      final later = _msg(messageId: 'b', sequence: 2, messageTime: 1000);

      final list = [later, earlier]..sort(MessageOrdering.ascending);

      expect(list.map((m) => m.messageId), ['a', 'b']);
    });

    test('本端乐观消息恒排在所有已定序消息之后', () {
      // 它是用户刚发的、最新的那条，必须在底部（哨兵 sequence 恒大于任何服务端序号）
      final old = _msg(messageId: 'a', sequence: 1, messageTime: 1000);
      final recent = _msg(messageId: 'b', sequence: 999, messageTime: 2000);
      final pending = _pending(messageId: 'tmp', messageTime: 1500);

      final list = [pending, recent, old]..sort(MessageOrdering.ascending);

      expect(list.map((m) => m.messageId), ['a', 'b', 'tmp']);
    });

    test('多条乐观消息之间按本地时间保持发出顺序', () {
      final first = _pending(messageId: 't1', messageTime: 1000);
      final second = _pending(messageId: 't2', messageTime: 2000);

      final list = [second, first]..sort(MessageOrdering.ascending);

      expect(list.map((m) => m.messageId), ['t1', 't2']);
    });

    test('哨兵不会与服务端序号相撞（即便会话序号大得离谱）', () {
      // 服务端 sequence 是每会话计数器，现实中远不及 1e9；哨兵取 1<<62，必须稳压
      final absurdServerSeq = _msg(messageId: 's', sequence: 1 << 40, messageTime: 1);
      final pending = _pending(messageId: 'p', messageTime: 1);

      expect(MessageOrdering.isPending(absurdServerSeq), isFalse);
      expect(MessageOrdering.isPending(pending), isTrue);
      expect(MessageOrdering.ascending(absurdServerSeq, pending), lessThan(0));
    });

    test('哨兵不溢出 int64', () {
      // base(1<<62 ≈ 4.6e18) + 毫秒时间戳(≈1.7e12) 必须仍为正数
      final far = DateTime(2100).millisecondsSinceEpoch;
      expect(MessageOrdering.pendingSequenceFor(far), greaterThan(0));
    });

    test('乐观消息拿到服务端 sequence 后归位到正确位置', () {
      final peer = _msg(messageId: 'peer', sequence: 100, messageTime: 5000);
      // 本端消息回包后 sequence=99：它其实早于对方那条，应归位到前面
      final acked = _msg(messageId: 'mine', sequence: 99, messageTime: 1);

      final list = [peer, acked]..sort(MessageOrdering.ascending);

      expect(list.map((m) => m.messageId), ['mine', 'peer']);
    });

    test('降序与升序严格互反（内存列表以降序维护，队首为最新）', () {
      final a = _msg(messageId: 'a', sequence: 1, messageTime: 3000);
      final b = _msg(messageId: 'b', sequence: 2, messageTime: 1000);
      final pending = _pending(messageId: 'p', messageTime: 2000);

      final asc = [a, b, pending]..sort(MessageOrdering.ascending);
      final desc = [a, b, pending]..sort(MessageOrdering.descending);

      expect(desc, asc.reversed.toList());
      expect(desc.first.messageId, 'p', reason: '乐观消息在倒序列表里应排队首');
    });

    test('排序稳定：等价键用 messageId 兜底，避免列表每次重建都跳动', () {
      // Dart 的 List.sort 不保证稳定，同 sequence（重复投递）必须有确定性兜底
      final x = _msg(messageId: 'x', sequence: 5, messageTime: 1000);
      final y = _msg(messageId: 'y', sequence: 5, messageTime: 1000);

      expect(MessageOrdering.ascending(x, y), lessThan(0));
      expect(MessageOrdering.ascending(y, x), greaterThan(0));
    });

    test('isPending 只认服务端尚未发号的消息', () {
      expect(MessageOrdering.isPending(_pending(messageId: 'a', messageTime: 1)), isTrue);
      expect(MessageOrdering.isPending(_msg(messageId: 'b', sequence: 1, messageTime: 1)), isFalse);
    });
  });

  group('SingleMessage.derivePeerId 会话身份', () {
    // 单聊消息天然双向，两个方向必须收敛到同一个 peerId —— 它取代双向 OR 的前提。
    // 漏掉一个方向就等于按会话查时丢一半消息。
    test('自己发的取 toId，对方发的取 fromId', () {
      expect(
        SingleMessage.derivePeerId(ownerId: 'me', fromId: 'me', toId: 'other'),
        'other',
      );
      expect(
        SingleMessage.derivePeerId(ownerId: 'me', fromId: 'other', toId: 'me'),
        'other',
      );
    });

    test('同一会话的双向消息落到同一会话身份', () {
      final sent = SingleMessage.derivePeerId(ownerId: 'me', fromId: 'me', toId: 'other');
      final received = SingleMessage.derivePeerId(ownerId: 'me', fromId: 'other', toId: 'me');
      expect(sent, received);
    });

    test('与 lucky-client 的 Rust single_peer_id 同口径', () {
      // Rust: if from_id == owner { to_id } else { from_id }
      expect(SingleMessage.derivePeerId(ownerId: 'a', fromId: 'a', toId: 'b'), 'b');
      expect(SingleMessage.derivePeerId(ownerId: 'a', fromId: 'b', toId: 'a'), 'b');
    });
  });
}
