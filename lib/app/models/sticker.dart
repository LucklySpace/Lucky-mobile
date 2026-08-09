import '../../config/app_config.dart';

/// 表情包，对应后端 `StickerPackVo`
class StickerPack {
  final String packId;
  final String code;
  final String name;
  final String? description;

  /// 封面图
  final String? url;

  final bool enabled;

  const StickerPack({
    required this.packId,
    required this.code,
    required this.name,
    this.description,
    this.url,
    this.enabled = true,
  });

  factory StickerPack.fromJson(Map<String, dynamic> json) {
    return StickerPack(
      packId: json['packId']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString(),
      url: json['url']?.toString(),
      enabled: json['enabled'] != false,
    );
  }

  String get coverUrl => AppConfig.getFullUrl(url);
}

/// 表情条目，对应后端 `StickerVo`（列表）与 `UserStickerVo`（收藏）
///
/// 两个 VO 的主键字段名不同——`StickerVo.stickerId` vs `UserStickerVo.id`——
/// 故收藏列表走 [Sticker.fromFavoriteJson]，不要混用。
class Sticker {
  /// 表情条目 ID，即消息体里的 `StickerMessageBody.id`
  final String stickerId;

  final String? packId;
  final String name;

  /// 图片地址：发送时直接内嵌进消息体，接收端零 RPC 渲染
  final String url;

  final int? sort;

  const Sticker({
    required this.stickerId,
    required this.name,
    required this.url,
    this.packId,
    this.sort,
  });

  factory Sticker.fromJson(Map<String, dynamic> json) {
    return Sticker(
      stickerId: json['stickerId']?.toString() ?? '',
      packId: json['packId']?.toString(),
      name: json['name']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      sort: json['sort'] is int
          ? json['sort'] as int
          : int.tryParse(json['sort']?.toString() ?? ''),
    );
  }

  /// 收藏列表（`UserStickerVo`）的主键字段是 `id`
  factory Sticker.fromFavoriteJson(Map<String, dynamic> json) {
    return Sticker(
      stickerId: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      sort: json['sort'] is int
          ? json['sort'] as int
          : int.tryParse(json['sort']?.toString() ?? ''),
    );
  }

  String get fullUrl => AppConfig.getFullUrl(url);

  bool get isValid => stickerId.isNotEmpty && url.isNotEmpty;
}
