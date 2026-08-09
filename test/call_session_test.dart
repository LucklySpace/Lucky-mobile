import 'package:flutter_im/app/models/call_session.dart';
import 'package:flutter_im/constants/app_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('newP2PRoomId', () {
    // 房间号 = call-p2p-<media>-<uuid>：自描述（看名即知私聊+视频/语音）+ 不编码 userId。
    // 与后端 Constants.P2P_ROOM_PREFIX、lucky-client newP2PRoomId 一致。
    test('带 call-p2p-<media>- 前缀、媒体类型可读', () {
      expect(newP2PRoomId(isVideo: true).startsWith('call-p2p-video-'), isTrue);
      expect(newP2PRoomId(isVideo: false).startsWith('call-p2p-voice-'), isTrue);
    });

    test('每次唯一且不含参与者 userId（第三方不可从房间号反推）', () {
      final a = newP2PRoomId(isVideo: true);
      final b = newP2PRoomId(isVideo: true);
      expect(a == b, isFalse);
      expect(a.contains('10001'), isFalse);
    });
  });

  group('MediaSession.fromJson', () {
    test('解析 LiveKit 后端', () {
      final session = MediaSession.fromJson({
        'provider': 'livekit',
        'roomId': 'p2p-1-2',
        'identity': '1',
        'livekit': {
          'serverUrl': 'ws://livekit:7880',
          'room': 'im-call-p2p-1-2',
          'token': 't.t.t',
          'expiresAt': 123,
        },
      });

      expect(session.isLiveKit, isTrue);
      expect(session.livekit?.serverUrl, 'ws://livekit:7880');
    });

  });

  group('CallSignal', () {
    test('解析服务端 join 广播（含成员花名册）', () {
      final signal = CallSignal.fromJson({
        'type': 'join',
        'roomId': 'p2p-1-2',
        'ownerId': '2',
        'body': 'joined',
        'userIds': ['1', '2'],
      });

      expect(signal.type, CallSignalType.join);
      expect(signal.userIds, ['1', '2']);
    });

    test('解析 mediaSession 下发', () {
      final signal = CallSignal.fromJson({
        'type': 'mediaSession',
        'roomId': 'p2p-1-2',
        'body': 'issued',
        'mediaSession': {'provider': 'livekit', 'roomId': 'p2p-1-2', 'identity': '1'},
      });

      expect(signal.type, CallSignalType.mediaSession);
      expect(signal.mediaSession?.provider, 'livekit');
    });

    test('leave 必须带 reason（服务端据此区分已挂断/已取消/已拒绝）', () {
      const signal = CallSignal(
        type: CallSignalType.leave,
        roomId: 'p2p-1-2',
        reason: CallLeaveReason.reject,
      );

      expect(signal.toJson()['reason'], 'reject');
      expect(signal.toJson()['type'], 'leave');
    });
  });

  group('CallStateFrame（阶段2 权威状态帧）', () {
    test('解析完整帧：participants + mediaSession + endReason', () {
      final frame = CallStateFrame.tryParse({
        'messageType': 1002,
        'type': 710,
        'roomId': 'p2p-1-2',
        'callId': 'c-1',
        'seq': 3,
        'sessionState': 'ESTABLISHING',
        'initiatorId': '1',
        'mediaType': 'voice',
        'participants': [
          {'userId': '1', 'state': 'CONNECTING'},
          {'userId': '2', 'state': 'CONNECTED'},
        ],
        'mediaSession': {
          'provider': 'livekit',
          'roomId': 'p2p-1-2',
          'identity': '2',
          'livekit': {'serverUrl': 'ws://lk', 'room': 'im-call-p2p-1-2', 'token': 't.t.t'},
        },
      });

      expect(frame, isNotNull);
      expect(frame!.sessionState, CallSessionState.establishing);
      expect(frame.mediaType, CallMediaKind.voice);
      expect(frame.participants['2'], 'CONNECTED');
      expect(frame.mediaSession?.livekit?.token, 't.t.t');
      expect(frame.isEnded, isFalse);
    });

    test('ENDED 帧带 endReason（IMCallResult 码）', () {
      final frame = CallStateFrame.tryParse({
        'roomId': 'p2p-1-2',
        'callId': 'c-1',
        'seq': 9,
        'sessionState': 'ENDED',
        'initiatorId': '1',
        'endReason': 2,
      });

      expect(frame!.isEnded, isTrue);
      expect(frame.endReason, 2);
    });

    test('缺 callId/seq 的帧不合法 → null（不臆造状态）', () {
      expect(CallStateFrame.tryParse({'roomId': 'p2p-1-2', 'sessionState': 'ACTIVE'}), isNull);
      expect(
        CallStateFrame.tryParse({'roomId': 'p2p-1-2', 'callId': 'c', 'seq': 0, 'sessionState': 'ACTIVE'}),
        isNull,
      );
    });
  });

  group('通话子信令码契约（对齐后端 IMCallSignalType / lucky-client CallType.ts）', () {
    test('700-710 逐码冻结', () {
      expect(CallType.rtcStartAudioCall.code, 700);
      expect(CallType.rtcStartVideoCall.code, 701);
      expect(CallType.rtcAccept.code, 702);
      expect(CallType.rtcReject.code, 703);
      expect(CallType.rtcCancel.code, 704);
      expect(CallType.rtcFailed.code, 705);
      expect(CallType.rtcHangup.code, 706);
      expect(CallType.rtcCandidate.code, 707);
      expect(CallType.rtcOffline.code, 708);
      expect(CallType.rtcRinging.code, 709);
      expect(CallType.rtcCallState.code, 710);
      expect(CallType.rtcStateSync.code, 711);
      expect(CallType.rtcSwitchToVoice.code, 712);
    });

    test('CallResult 码与后端 IMCallResult 逐码一致（含忙线）', () {
      expect(CallResult.completed.code, 0);
      expect(CallResult.canceled.code, 1);
      expect(CallResult.rejected.code, 2);
      expect(CallResult.noAnswer.code, 3);
      expect(CallResult.failed.code, 4);
      expect(CallResult.busy.code, 5);
      expect(CallResult.fromCode(99), CallResult.failed);
    });

    test('call.state 会话级状态字符串与后端 IMCallState.STATE_* 逐字一致', () {
      expect(CallSessionState.inviting, 'INVITING');
      expect(CallSessionState.ringing, 'RINGING');
      expect(CallSessionState.establishing, 'ESTABLISHING');
      expect(CallSessionState.active, 'ACTIVE');
      expect(CallSessionState.ended, 'ENDED');
    });
  });
}
