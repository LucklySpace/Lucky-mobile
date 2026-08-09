import 'package:flutter_im/app/services/business_notification.dart';
import 'package:flutter_test/flutter_test.dart';

BusinessNotificationRoute? _route(String eventType, {String? entityId}) {
  return resolveBusinessNotificationRoute(
    BusinessNotificationEvent(eventType: eventType, entityId: entityId),
  );
}

void main() {
  group('resolveBusinessNotificationRoute', () {
    // eventType 取值即服务端 im-business NotificationEventType 的常量，
    // 客户端按点分前缀路由——两侧必须同步。
    test('friend.request.* → 好友申请列表', () {
      for (final eventType in [
        'friend.request.created',
        'friend.request.handled',
      ]) {
        expect(
          _route(eventType)?.target,
          BusinessNotificationTarget.newFriends,
          reason: eventType,
        );
      }
    });

    test('friend.relation.* → 联系人列表', () {
      for (final eventType in [
        'friend.relation.created',
        'friend.relation.removed',
      ]) {
        expect(
          _route(eventType)?.target,
          BusinessNotificationTarget.contacts,
          reason: eventType,
        );
      }
    });

    // 这两个曾被静默丢弃：路由此前只认 friend.relation，服务端广播了、端上却当未识别跳过。
    // 备注/拉黑都直接体现在联系人列表上，必须命中 contacts。
    test('friend.blacklist / friend.remark → 联系人列表（非 relation 前缀也要命中）', () {
      for (final eventType in [
        'friend.blacklist.changed',
        'friend.remark.updated',
      ]) {
        expect(
          _route(eventType)?.target,
          BusinessNotificationTarget.contacts,
          reason: eventType,
        );
      }
    });

    /// 群备注私有、只同步本人多端；它体现在群列表的展示名上，故刷群列表即可，
    /// 不必刷成员列表（别人的备注与我无关，也拉不到）。
    test('group.remark.updated → 群列表，且不触发成员刷新', () {
      final route = _route('group.remark.updated', entityId: '20001');
      expect(route?.target, BusinessNotificationTarget.groups);
      expect(route?.refreshGroupMembers, isFalse);
    });

    // 曾经的 bug：群主改群名后，其它成员的群列表更新了、聊天标题却一直挂着旧群名——
    // 因为只刷了群列表，没刷会话列表（标题的真正来源）。
    test('改群资料 / 群备注 / 好友备注 → 必须重拉会话列表', () {
      for (final eventType in [
        'group.info.updated',
        'group.remark.updated',
        'group.dismissed',
        'friend.remark.updated',
      ]) {
        expect(_route(eventType)?.refreshChats, isTrue, reason: eventType);
      }
    });

    // 不该无脑全刷：与标题无关的事件重拉会话列表纯属浪费
    test('与会话标题无关的事件不重拉会话列表', () {
      for (final eventType in [
        'group.member.added',
        'group.announcement.updated',
        'friend.relation.created',
        'friend.blacklist.changed',
      ]) {
        expect(_route(eventType)?.refreshChats, isFalse, reason: eventType);
      }
    });

    /// device.* 是 im-connect（而非 im-business）下发的：只有连接层知道谁连上/断开了。
    /// 它是新前缀——不加路由的话服务端广播了、端上静默丢弃（friend.remark 就这么漏过）。
    test('device.* → 设备列表，且不牵连其它列表', () {
      final route = _route('device.online.changed');
      expect(route?.target, BusinessNotificationTarget.devices);
      expect(route?.refreshChats, isFalse);
      expect(route?.refreshGroupMembers, isFalse);
      expect(route?.refreshGroupInfo, isFalse);
    });

    test('conversation.* → 会话列表（多端同步）', () {
      for (final eventType in [
        'conversation.setting.updated',
        'conversation.created',
        'conversation.cleared',
      ]) {
        expect(
          _route(eventType)?.target,
          BusinessNotificationTarget.conversations,
          reason: eventType,
        );
      }
    });

    test('group.* → 群列表', () {
      for (final eventType in [
        'group.created',
        'group.dismissed',
        'group.info.updated',
        'group.member.added',
        'group.owner.transferred',
      ]) {
        expect(
          _route(eventType)?.target,
          BusinessNotificationTarget.groups,
          reason: eventType,
        );
      }
    });

    test('成员类事件需要刷新群成员', () {
      expect(_route('group.member.added')?.refreshGroupMembers, isTrue);
      expect(_route('group.owner.transferred')?.refreshGroupMembers, isTrue);
      expect(_route('group.join.request.created')?.refreshGroupMembers, isTrue);

      expect(_route('group.created')?.refreshGroupMembers, isFalse);
    });

    test('资料类事件需要刷新群资料', () {
      expect(_route('group.info.updated')?.refreshGroupInfo, isTrue);
      expect(_route('group.announcement.updated')?.refreshGroupInfo, isTrue);
      expect(_route('group.setting.updated')?.refreshGroupInfo, isTrue);
      expect(_route('group.dismissed')?.refreshGroupInfo, isTrue);

      expect(_route('group.created')?.refreshGroupInfo, isFalse);
    });

    test('群事件带出群 ID（用于定向刷成员）', () {
      expect(_route('group.member.added', entityId: 'g-42')?.groupId, 'g-42');
    });

    test('无法识别的 eventType 返回 null', () {
      expect(_route('unknown.event'), isNull);
      expect(_route('groupx.created'), isNull);
      expect(_route(''), isNull);
      expect(resolveBusinessNotificationRoute(null), isNull);
    });
  });

  group('BusinessNotificationEvent.fromJson', () {
    test('解析服务端 BusinessNotificationEvent 载荷', () {
      final event = BusinessNotificationEvent.fromJson({
        'eventType': 'group.member.added',
        'entityType': 'group',
        'entityId': '1001',
        'actorId': '2002',
      });

      expect(event?.eventType, 'group.member.added');
      expect(event?.entityId, '1001');
      expect(event?.actorId, '2002');
    });

    test('缺 eventType 或非 Map 时返回 null', () {
      expect(BusinessNotificationEvent.fromJson({'entityId': '1'}), isNull);
      expect(BusinessNotificationEvent.fromJson('not-a-map'), isNull);
      expect(BusinessNotificationEvent.fromJson(null), isNull);
    });
  });
}
