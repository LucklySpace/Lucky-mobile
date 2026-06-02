/// 群加入方式（对齐后端 GroupCommandDto.applyJoinType）
abstract class GroupJoinMode {
  static const forbidden = 0;
  static const approval = 1;
  static const free = 2;

  static String label(int? mode) {
    switch (mode) {
      case forbidden:
        return '禁止申请';
      case free:
        return '自由加入';
      case approval:
      default:
        return '需要审批';
    }
  }
}
