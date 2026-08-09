import 'package:flutter_test/flutter_test.dart';

/// 复刻 ChatMessageController 里消息列表的窗口化与分页 offset 口径。
///
/// 这两件事必须自洽：列表按时间倒序（最新在前），窗口化裁掉的是**尾部（最旧）**，
/// 而分页 offset 是从列表长度推导的。裁多少 → offset 就退多少 → 下次向上翻会把裁掉的那批读回来。
/// 如果 offset 用独立的页码游标（此前的写法），裁剪后游标会指向一个已经不在列表里的位置，
/// 被裁掉的消息就永远翻不回来了——本测试锁住这个不变量。
class _Window {
  _Window(this.maxInMemory);

  final int maxInMemory;
  final List<int> items = []; // 用 messageId 的整数代指，越大越新

  /// 新消息插入队首后裁掉尾部溢出
  void prepend(int id) {
    if (items.contains(id)) return;
    items.insert(0, id);
    if (items.length > maxInMemory) {
      items.removeRange(maxInMemory, items.length);
    }
  }

  /// 分页 offset = 当前列表长度
  int get nextOffset => items.length;

  /// 从「库」里向上翻一页（库是完整的倒序列表）
  void loadMore(List<int> db, int pageSize) {
    final page = db.skip(nextOffset).take(pageSize);
    final existing = items.toSet();
    items.addAll(page.where((e) => !existing.contains(e)));
  }
}

void main() {
  group('消息列表窗口化 + 分页 offset', () {
    test('未超上限时不裁剪', () {
      final w = _Window(300);
      for (var i = 0; i < 100; i++) {
        w.prepend(i);
      }
      expect(w.items.length, 100);
    });

    test('超出上限后裁掉最旧的，最新的保留', () {
      final w = _Window(10);
      for (var i = 0; i < 15; i++) {
        w.prepend(i); // i 越大越新 → 插到队首
      }

      expect(w.items.length, 10);
      expect(w.items.first, 14); // 最新
      expect(w.items.last, 5); // 最旧的 0..4 已被裁掉
    });

    test('内存列表始终是库的「最新 N 条连续前缀」——这是 offset 推导成立的前提', () {
      // 收到过的每条消息都已落库，所以库 = 倒序的 14..0（共 15 条）
      final db = List.generate(15, (i) => 14 - i);

      final w = _Window(10);
      for (var i = 0; i < 15; i++) {
        w.prepend(i);
      }

      // 内存里是最新 10 条：14..5，恰好是 db 的前 10 项
      expect(w.items, db.take(10).toList());
    });

    test('被裁掉的消息能通过向上翻页重新读回（offset 由列表长度推导）', () {
      final db = List.generate(15, (i) => 14 - i); // 14,13,...,0

      final w = _Window(10);
      for (var i = 0; i < 15; i++) {
        w.prepend(i);
      }
      // 此刻内存里只有 14..5，最旧的 4..0 被裁了
      expect(w.items.last, 5);
      expect(w.items.contains(0), isFalse);

      // 向上翻一页：offset=10 → 库里第 10 条往后，正好就是被裁掉的 4,3,2,1,0
      w.loadMore(db, 5);

      expect(w.items.contains(4), isTrue);
      expect(w.items.contains(0), isTrue);
      // 且没有重复
      expect(w.items.toSet().length, w.items.length);
    });

    test('分页读回的消息不会重复（realtime 插入与分页可能撞同一条）', () {
      final db = List.generate(20, (i) => 19 - i);

      final w = _Window(300);
      w.prepend(19);
      w.prepend(18);

      w.loadMore(db, 5); // 会带出 19,18（已在内存）+ 17,16,15

      expect(w.items.where((e) => e == 19).length, 1);
      expect(w.items.where((e) => e == 18).length, 1);
      expect(w.items.contains(17), isTrue);
    });

    test('重复 id 不会被重复插入', () {
      final w = _Window(300);
      w.prepend(1);
      w.prepend(1);
      expect(w.items.length, 1);
    });
  });
}
