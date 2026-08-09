/// SQL `LIKE` 模式构造。
class SqlLike {
  const SqlLike._();

  /// 转义字符。SQL 侧必须配套写 `LIKE :pattern ESCAPE '\'`，否则转义不生效。
  static const escapeChar = r'\';

  /// 把**用户输入**包装成安全的 `LIKE` 模式（前后加 `%` 做包含匹配）。
  ///
  /// 必须转义 `%`、`_` 和转义符自身：直接在 SQL 里拼 `'%' || :keyword || '%'`（此前的写法）
  /// 会把用户输入当成模式的一部分——搜 `%` 匹配全部、搜 `_` 匹配任意单字，是实打实的 bug。
  ///
  /// 转义符自身要**先**替换，否则会把后面新插入的转义符再转义一遍。
  static String contains(String keyword) {
    final escaped = keyword
        .replaceAll(escapeChar, '$escapeChar$escapeChar')
        .replaceAll('%', '$escapeChar%')
        .replaceAll('_', '${escapeChar}_');
    return '%$escaped%';
  }
}
