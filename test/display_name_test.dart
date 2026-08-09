import 'package:flutter_im/app/models/friend.dart';
import 'package:flutter_im/app/models/group_member.dart';
import 'package:flutter_test/flutter_test.dart';

/// 显示名口径必须与桌面端 resolveMemberName / resolveFriendName 一致：
/// 「我的叫法」永远压过「他的叫法」——向主流 IM 看齐。
void main() {
  GroupMember member(
          {String? friendRemark, String? groupNickname, String name = '王小二'}) =>
      GroupMember(
        userId: '7',
        name: name,
        avatar: '',
        groupNickname: groupNickname,
        friendRemark: friendRemark,
      );

  group('GroupMember.displayName（群成员）', () {
    test('好友备注 > 群昵称 > 用户昵称', () {
      expect(
        member(friendRemark: '老王', groupNickname: '群里的老王').displayName,
        '老王',
      );
      expect(member(groupNickname: '群里的老王').displayName, '群里的老王');
      expect(member().displayName, '王小二');
    });

    // 清空时服务端写 NULL，但 JSON 往返（fromJson 的 ?? ''）会变成空串。
    // 若用 `!= null` 判断，空串会被当成「已设置」→ 显示空白。
    test('空串=未设置：必须继续回退，不能显示空白', () {
      expect(member(friendRemark: '', groupNickname: '群里的老王').displayName,
          '群里的老王');
      expect(member(friendRemark: '', groupNickname: '').displayName, '王小二');
    });

    test('三个都没有时兜底，不显示空白', () {
      expect(member(friendRemark: '', groupNickname: '', name: '').displayName,
          '未知用户');
    });
  });

  group('Friend.displayName（好友）', () {
    test('备注 > 昵称，空串继续回退', () {
      expect(
        Friend(userId: '1', friendId: '7', name: '王小二', remark: '老王')
            .displayName,
        '老王',
      );
      expect(
        Friend(userId: '1', friendId: '7', name: '王小二', remark: '').displayName,
        '王小二',
      );
      expect(
          Friend(userId: '1', friendId: '7', name: '王小二').displayName, '王小二');
    });
  });

  // 气泡上的发送者名走 resolveSenderDisplay → displayName，与桌面端
  // deriveSenderIdentity / Rust load_member_identities 同口径。
  group('resolveSenderDisplay（群聊气泡发送者名）', () {
    test('按 displayName 口径：好友备注 > 群昵称 > 用户昵称', () {
      final members = {
        '7': member(friendRemark: '王哥', groupNickname: '群里的老王'),
        '8': const GroupMember(
            userId: '8', name: '李四', avatar: '', groupNickname: '群里的老李'),
        '9': const GroupMember(userId: '9', name: '张三', avatar: ''),
      };
      expect(GroupMember.resolveSenderDisplay(members, '7').name, '王哥');
      expect(GroupMember.resolveSenderDisplay(members, '8').name, '群里的老李');
      expect(GroupMember.resolveSenderDisplay(members, '9').name, '张三');
    });

    test('查不到成员（退群/未同步）时兜底，不显示空白', () {
      expect(GroupMember.resolveSenderDisplay({}, '99').name, '用户99');
    });
  });

  group('copyWith 清空语义', () {
    // copyWith 是 `x ?? this.x`：null=不改。清空只能靠传空串。
    test('传空串能真正清空群昵称，传 null 保持不变', () {
      final m = member(groupNickname: '群里的老王');
      expect(m.copyWith(groupNickname: '').groupNickname, '');
      expect(m.copyWith(groupNickname: '').displayName, '王小二');
      expect(m.copyWith().groupNickname, '群里的老王');
    });
  });
}
