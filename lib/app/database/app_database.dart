// database.dart

// required package imports
import 'dart:async';

import 'package:floor/floor.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import '../../constants/app_message.dart';
import '../database/dao/friend_dao.dart';
import '../models/chats.dart';
import '../services/message_ordering.dart';
import '../services/message_search_index.dart';
import '../models/friend.dart';
import '../models/group_message.dart';
import '../models/single_message.dart';
import './dao/chats_dao.dart';
import './dao/group_message_dao.dart';
import './dao/single_message_dao.dart';

//import 'converter/converter.dart';

part 'app_database.g.dart'; // the generated code will be there

/// v1 → v2：好友拉黑列由 `black` 更名为 `isBlacklisted`（对齐后端 FriendProfileVo）。
///
/// 用「新增列 + 回填」而非 `ALTER TABLE … RENAME COLUMN`：后者要求 SQLite ≥ 3.25，
/// 而 sqflite 用的是系统 SQLite，旧 Android（API < 30）达不到。
/// 遗留的 `black` 列可空、无约束，留着不影响读写。
final migration1to2 = Migration(1, 2, (database) async {
  await database.execute('ALTER TABLE `friend` ADD COLUMN `isBlacklisted` INTEGER');
  await database.execute('UPDATE `friend` SET `isBlacklisted` = `black`');
});

/// v2 → v3：消息表新增发送状态与客户端临时 ID，用于「乐观发送 + 失败重发」。
///
/// 历史数据全部来自服务端（能落到库里就说明已经发送成功），所以回填成 `sent`(1)。
/// 失败的消息必须能落库，否则重启 App 后连"哪条没发出去"都看不到，更别提重发。
final migration2to3 = Migration(2, 3, (database) async {
  for (final table in ['single_message', 'group_message']) {
    await database.execute(
      'ALTER TABLE `$table` ADD COLUMN `sendStatus` INTEGER NOT NULL DEFAULT 1',
    );
    await database.execute(
      'ALTER TABLE `$table` ADD COLUMN `messageTempId` TEXT',
    );
  }
});

/// v3 → v4：会话表新增 `syncedUpTo` —— 历史消息增量拉取的游标。
///
/// 此前用「消息表的 `MAX(sequence)`」当游标，那是**高水位**语义（我见过的最大序号），
/// 而增量拉取需要的是**完整性**语义（我已经完整拥有到哪）。乱序到达时两者不等价：
/// 实时消息 seq=7 先落库把最大值顶到 7，随后 `sequence > 7` 的拉取就把 1~6 永久跳过——丢消息的根因。
///
/// 回填 **0** 而非既有的 MAX(sequence)：0 表示「尚未证明同步过任何区间」，
/// 升级后每个会话首次同步从头拉一遍，把历史上被跳过的空洞一次补齐。upsert 幂等，重复拉无害。
final migration3to4 = Migration(3, 4, (database) async {
  await database.execute(
    'ALTER TABLE `chats` ADD COLUMN `syncedUpTo` INTEGER NOT NULL DEFAULT 0',
  );
});

/// v4 → v5：消息表补会话内分页索引（此前两张消息表**一个索引都没有**，翻页是全表扫描）。
///
/// 列序对齐各自的查询条件，`sequence` 作第三列服务排序键（见两个实体的 `indices` 注释）。
/// 单聊只建 `(toId, fromId, sequence)` 一个：会话条件是双向 OR，SQLite 用 MULTI-INDEX OR
/// 让同一索引覆盖两个分支，反向索引纯属冗余。
///
/// 新装由实体声明建表时直接带上，本迁移只补老库；`IF NOT EXISTS` 保证两条路径都幂等。
final migration4to5 = Migration(4, 5, (database) async {
  await database.execute(
    'CREATE INDEX IF NOT EXISTS `index_single_message_toId_fromId_sequence` '
    'ON `single_message` (`toId`, `fromId`, `sequence`)',
  );
  await database.execute(
    'CREATE INDEX IF NOT EXISTS `index_group_message_ownerId_groupId_sequence` '
    'ON `group_message` (`ownerId`, `groupId`, `sequence`)',
  );
});

/// v5 → v6：单聊补**会话身份列** `peerId`，并把乐观占位的 `sequence` 从 0 改为**哨兵**。
///
/// 两件事都是为了让分页 `ORDER BY sequence DESC` 能被索引**直接出序**（零排序）：
///
/// 1. `peerId`：单聊此前靠双向 `(from=我 AND to=对方) OR (from=对方 AND to=我)` 定位会话，
///    这个 OR 让 SQLite 走 MULTI-INDEX OR，两路有序流不做归并 → 排序必退临时 B 树。
///    收敛成恒定单列后即可 `WHERE peerId=? ORDER BY sequence DESC` 走索引。
///    回填按 owner 视角：**两个方向都要指向对端**，漏掉一个方向就等于丢一半历史。
/// 2. 哨兵 `sequence`：占位用 0 时，SQL 必须写 `ORDER BY (sequence <= 0) DESC, ...` 把它捞到
///    最新一端，而这个表达式让索引无法服务排序。改成恒大于服务端序号的哨兵后，单列排序即可。
///    `sequence = 0` 的行只可能是本端占位（服务端消息恒 ≥ 1），故按 messageTime 换算成哨兵。
///
/// 索引随之替换：`(toId, fromId, sequence)` → `(peerId, sequence)`，旧的留着只会白摊写入成本。
final migration5to6 = Migration(5, 6, (database) async {
  await database.execute(
    'ALTER TABLE `single_message` ADD COLUMN `peerId` TEXT NOT NULL DEFAULT \'\'',
  );
  await database.execute(
    'UPDATE `single_message` SET `peerId` = '
    'CASE WHEN `fromId` = `ownerId` THEN `toId` ELSE `fromId` END',
  );
  // 占位（sequence=0）→ 哨兵：与 MessageOrdering.pendingSequenceFor 同口径（1<<62 + messageTime）
  for (final table in ['single_message', 'group_message']) {
    await database.execute(
      'UPDATE `$table` SET `sequence` = ${MessageOrdering.pendingSequenceBase} + `messageTime` '
      'WHERE `sequence` = 0',
    );
  }
  await database.execute('DROP INDEX IF EXISTS `index_single_message_toId_fromId_sequence`');
  await database.execute(
    'CREATE INDEX IF NOT EXISTS `index_single_message_peerId_sequence` '
    'ON `single_message` (`peerId`, `sequence`)',
  );
});

/// v6 → v7：建立聊天记录全文检索索引（FTS4），并为**存量消息**一次性回填。
///
/// 之前的搜索是 `messageBody LIKE '%kw%'` 直接搜 JSON 原文，有三个真问题：
/// 搜 "text" 命中每一条文本消息（匹配到 JSON 的 key）、搜 "http"/"png" 命中每一张图片
/// （匹配到 URL）、正文里带引号的消息搜不到（JSON 里存成 `\"`）。改为只索引正文纯文本。
///
/// 回填必须在 Dart 侧做：正文要从 JSON 里取出来再分词，而 SQLite 的 `json_extract` 依赖
/// JSON1 扩展，Android 的系统 SQLite 不保证有（本文件 v1→v2 的注释也记着同类版本坑）。
/// 分批读写避免一次性把大表读进内存。
final migration6to7 = Migration(6, 7, (database) async {
  await MessageSearchIndex.ensureTables(database);

  const batchSize = 500;
  for (final spec in [
    (table: 'single_message', messageType: MessageType.singleMessage.code),
    (table: 'group_message', messageType: MessageType.groupMessage.code),
  ]) {
    var offset = 0;
    while (true) {
      // 只捞文本类消息：其余类型没有可检索正文，捞出来也是白解析
      final rows = await database.rawQuery(
        'SELECT messageId, ownerId, messageBody, messageContentType '
        'FROM `${spec.table}` WHERE messageContentType IN (1, 2, 3) '
        'ORDER BY messageId LIMIT ? OFFSET ?',
        [batchSize, offset],
      );
      if (rows.isEmpty) break;

      for (final row in rows) {
        await MessageSearchIndex.upsert(
          database,
          messageId: row['messageId']?.toString() ?? '',
          ownerId: row['ownerId']?.toString() ?? '',
          messageType: spec.messageType,
          rawBody: row['messageBody']?.toString(),
          contentType: (row['messageContentType'] as int?) ?? 0,
        );
      }
      if (rows.length < batchSize) break;
      offset += batchSize;
    }
  }
});

/// 数据库打开回调（每次打开都跑，幂等）：一处覆盖「新装 + 升级」两条路径，补齐
/// **非实体声明**的运行时 schema：
///  1. FTS 虚拟表（floor 的 @Fts4 生成不出 notindexed= 选项，故手工建表，见 [MessageSearchIndex]）；
///  2. `chats(ownerId, toId)` 覆盖索引：`getChatByOwnerIdAndToId` 每条实时消息都调一次，
///     此前无索引 → 全表扫描。放这里而非加 `@Index`+迁移，是为了不动 floor 实体/codegen。
Future<void> ensureRuntimeSchema(sqflite.DatabaseExecutor database) async {
  await MessageSearchIndex.ensureTables(database);
  await database.execute(
    'CREATE INDEX IF NOT EXISTS `index_chats_ownerId_toId` '
    'ON `chats` (`ownerId`, `toId`)',
  );
}

/// 按版本顺序排列，`main.dart` 打开数据库时逐条应用
final appDatabaseMigrations = <Migration>[
  migration1to2,
  migration2to3,
  migration3to4,
  migration4to5,
  migration5to6,
  migration6to7,
];

//@TypeConverters([StringListConverter, DateTimeConverter])
@Database(version: 7, entities: [
  Chats,
  Friend,
  GroupMessage,
  SingleMessage,
])
abstract class AppDatabase extends FloorDatabase {
  ChatsDao get chatsDao;

  FriendDao get friendDao;

  SingleMessageDao get singleMessageDao;

  GroupMessageDao get groupMessageDao;
}

//在使用 Flutter 的 Floor ORM 框架时，如果无法引用 $FloorAppDatabase，可能是由于以下原因：
//未生成数据库代码：Floor 通过代码生成器创建数据库相关代码，包括 $FloorAppDatabase。如果未运行代码生成命令，可能导致无法引用该类。
//解决方案：在项目根目录的终端运行以下命令：
//flutter packages pub run build_runner build
//此命令将生成必要的数据库代码。如果希望在代码更改时自动生成代码，可以使用：
//flutter packages pub run build_runner watch
//这将监听文件变化并自动生成代码。
//
//文件命名不一致：确保数据库定义文件的文件名与 part 指令中的文件名一致。例如，如果数据库定义在 app_database.dart 中，文件顶部应包含：

//part 'app_database.g.dart';
//不一致的命名可能导致代码生成失败。
//
//缺少必要的依赖：确保在 pubspec.yaml 中添加了 Floor 和 build_runner 依赖：
//
//yaml
//复制
//编辑
//dependencies:
//floor: ^1.0.0
//
//dev_dependencies:
//build_runner: ^2.0.0
//然后运行 flutter pub get 获取依赖。
//
//代码生成冲突：如果之前生成的代码存在冲突，可能导致生成失败。
//
//解决方案：先清理生成的代码，然后重新生成：

//flutter packages pub run build_runner clean
//flutter packages pub run build_runner build --delete-conflicting-outputs
//这将删除冲突的输出并重新生成代码。
//
//通过以上步骤，您应该能够解决无法引用 $FloorAppDatabase 的问题。如果问题仍然存在，建议检查项目配置和代码，以确保所有设置正确。
