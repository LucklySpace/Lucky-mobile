import 'package:flutter_im/app/models/call_session.dart';
import 'package:flutter_im/app/models/message_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MessageSendStatus —— 排队 vs 失败的区分', () {
    // 这个区分是离线队列能成立的前提：
    // - 网络不通 → queued，网络恢复后自动重发（用户什么都不用做）
    // - 服务端明确拒绝（禁言/参数不合法）→ failed，不能自动重试，
    //   否则会拿着一个必然被拒的请求无限刷屏
    test('queued 与 failed 是不同的状态，编码不同', () {
      expect(MessageSendStatus.queued.code, 3);
      expect(MessageSendStatus.failed.code, 2);
      expect(MessageSendStatus.queued, isNot(MessageSendStatus.failed));
    });

    test('queued 与 failed 都属于「还没发出去」，但只有 queued 会被自动冲刷', () {
      expect(MessageSendStatus.queued.isPending, isTrue);
      expect(MessageSendStatus.failed.isPending, isTrue);
      expect(MessageSendStatus.sent.isPending, isFalse);

      expect(MessageSendStatus.queued.isQueued, isTrue);
      expect(MessageSendStatus.failed.isQueued, isFalse);
    });

    test('编码往返（落库/读库不能丢状态）', () {
      for (final status in MessageSendStatus.values) {
        expect(MessageSendStatus.fromCode(status.code), status);
      }
    });

    test('未知编码按「已发送」解释（服务端下发的消息与历史数据都没有这个字段）', () {
      expect(MessageSendStatus.fromCode(null), MessageSendStatus.sent);
      expect(MessageSendStatus.fromCode(99), MessageSendStatus.sent);
    });
  });

  group('MediaSession —— 媒体后端选择', () {
    // 后端 lucky.im.media.provider 默认是 livekit；客户端必须按下发的 provider 选实现，
    // 选错了通话就是打不通。
    test('provider=livekit → 走 LiveKit，且带 livekit 连接参数', () {
      final session = MediaSession.fromJson({
        'provider': 'livekit',
        'roomId': 'p2p-1-2',
        'identity': '1',
        'livekit': {
          'serverUrl': 'ws://livekit:7880',
          'room': 'im-call-p2p-1-2',
          'token': 't.t.t',
        },
      });

      expect(session.isLiveKit, isTrue);
      expect(session.livekit?.token, 't.t.t');
    });

    test('provider 未知时 isLiveKit 不成立（调用方应如实报错而非静默失败）', () {
      final session = MediaSession.fromJson({'provider': 'whatever'});
      expect(session.isLiveKit, isFalse);
    });
  });
}
