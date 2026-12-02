import '../../utils/api_response.dart';

/// 处罚记录模型（对应后端 GET /api/v1/risk/punishments/mine 返回的裸数组项）。
///
/// 时间字段为 **epoch 毫秒**（服务端 Long 经全局 `ToStringSerializer` 序列化成数字字符串），
/// 统一走 [ApiResponse.parseEpochMillis] 解析。[expireTimeEpochMillis] 为空表示**永久处罚**。
class RiskPunishment {
  /// 处罚记录 ID（申诉时回传 punishmentId）
  final String id;

  /// 处罚类型（如 MUTE / BAN 等，展示走 i18n `risk.type.*` 兜底原值）
  final String punishmentType;

  /// 处置动作（后端下发的动作描述）
  final String action;

  /// 处罚原因
  final String reason;

  /// 生效时间（epoch 毫秒）
  final int startTimeEpochMillis;

  /// 到期时间（epoch 毫秒）；为空表示永久
  final int? expireTimeEpochMillis;

  /// 申诉状态：NONE / PENDING / APPROVED / REJECTED
  final String appealStatus;

  RiskPunishment({
    required this.id,
    required this.punishmentType,
    required this.action,
    required this.reason,
    required this.startTimeEpochMillis,
    this.expireTimeEpochMillis,
    required this.appealStatus,
  });

  factory RiskPunishment.fromJson(Map<String, dynamic> json) {
    final expire = json['expireTimeEpochMillis'];
    return RiskPunishment(
      id: json['id']?.toString() ?? '',
      punishmentType: json['punishmentType']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
      reason: json['reason']?.toString() ?? '',
      startTimeEpochMillis:
          ApiResponse.parseEpochMillis(json['startTimeEpochMillis']),
      // null 语义（永久）必须保留：不能被 parseEpochMillis 的默认 0 抹平
      expireTimeEpochMillis:
          expire == null ? null : ApiResponse.parseEpochMillis(expire),
      appealStatus: json['appealStatus']?.toString() ?? 'NONE',
    );
  }

  /// 永久处罚（无到期时间）
  bool get isPermanent => expireTimeEpochMillis == null;

  /// 是否仍可发起申诉（未申诉过）
  bool get canAppeal => appealStatus == 'NONE';
}
