import 'dart:io';

import 'package:get/get.dart';

import '../core/auth/session_user_mixin.dart';
import '../core/base/base_controller.dart';
import '../models/sticker.dart';
import '../services/upload_service.dart';

/// 表情包控制器
///
/// 对接 im-business 的 `/api/v1/sticker/**`：上架的包、我收藏的包、我收藏的单个表情。
/// 表情图片地址由列表接口直接返回，发送时内嵌进 `StickerMessageBody.url`，
/// 接收端无需再回查（与后端「消息体内嵌 url、零 RPC」的口径一致）。
class StickerController extends BaseController with SessionUserMixin {
  /// 我收藏的表情包（表情面板的分组）
  final RxList<StickerPack> collectedPacks = <StickerPack>[].obs;

  /// 我收藏的单个表情（面板首个分组）
  final RxList<Sticker> favorites = <Sticker>[].obs;

  /// packId → 该包下的表情条目（懒加载后缓存）
  final RxMap<String, List<Sticker>> stickersByPack =
      <String, List<Sticker>>{}.obs;

  /// 商店里全部上架的包（收藏管理页用）
  final RxList<StickerPack> storePacks = <StickerPack>[].obs;

  AuthEventSubscription? _authSubscription;

  @override
  void onReady() {
    super.onReady();
    // bindAuthEvents 在已登录时会立即回调 onSessionReady，无需额外补一次
    _authSubscription = bindAuthEvents(
      onSessionReady: (_) => loadPanel(),
      onSessionCleared: resetOnLogout,
    );
  }

  @override
  void onClose() {
    _authSubscription?.cancel();
    super.onClose();
  }

  void resetOnLogout() {
    collectedPacks.clear();
    favorites.clear();
    stickersByPack.clear();
    storePacks.clear();
  }

  /// 加载表情面板所需数据（收藏的表情 + 收藏的包）
  Future<void> loadPanel() async {
    if (!ensureLoggedIn(showMessage: false)) return;
    await Future.wait([
      loadFavorites(),
      loadCollectedPacks(),
    ], eagerError: false);
  }

  Future<void> loadFavorites() async {
    final response = await apiService.getFavoriteStickers(userId.value);
    handleApiResponse(response, onSuccess: (data) {
      favorites.value = data.where((s) => s.isValid).toList();
    }, silent: true);
  }

  Future<void> loadCollectedPacks() async {
    final response = await apiService.getCollectedStickerPacks(userId.value);
    handleApiResponse(response, onSuccess: (data) {
      collectedPacks.value = data;
    }, silent: true);
  }

  /// 商店：全部上架的包
  Future<void> loadStorePacks() async {
    final response = await apiService.getStickerPacks();
    handleApiResponse(response, onSuccess: (data) {
      storePacks.value = data.where((p) => p.enabled).toList();
    });
  }

  /// 某个包下的表情（已缓存则直接返回）
  Future<List<Sticker>> loadStickers(String packId,
      {bool force = false}) async {
    if (!force) {
      final cached = stickersByPack[packId];
      if (cached != null) return cached;
    }

    final response = await apiService.getStickersByPack(packId);
    var stickers = <Sticker>[];
    handleApiResponse(response, onSuccess: (data) {
      stickers = data.where((s) => s.isValid).toList();
      stickersByPack[packId] = stickers;
    }, silent: true);
    return stickers;
  }

  Future<bool> collectPack(String packId) async {
    if (!ensureLoggedIn()) return false;
    final response = await apiService.collectStickerPack(packId, userId.value);

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      await loadCollectedPacks();
      showSuccess('已添加表情包');
    });
    return success;
  }

  Future<bool> uncollectPack(String packId) async {
    if (!ensureLoggedIn()) return false;
    final response =
        await apiService.uncollectStickerPack(packId, userId.value);

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      collectedPacks.removeWhere((p) => p.packId == packId);
      stickersByPack.remove(packId);
      showSuccess('已移除表情包');
    });
    return success;
  }

  // ==================== 收藏单张图片表情 ====================

  /// 添加一张本地图片为个人表情。
  ///
  /// 两步（与 lucky-client 一致）：先经 im-oss 上传拿到 url，再调 `/sticker/favorite` 登记。
  /// 上传失败会抛异常，这里捕获并提示，不让异常冒到 UI。
  Future<bool> addFavorite(File file) async {
    if (!ensureLoggedIn()) return false;
    try {
      final uploaded =
          await UploadService.to.upload(file, scene: UploadScene.image);
      final response = await apiService.addFavoriteSticker({
        'userId': int.tryParse(userId.value) ?? userId.value,
        'url': uploaded.path,
        if (uploaded.name != null) 'name': uploaded.name,
        if (uploaded.type != null) 'contentType': uploaded.type,
        if (uploaded.size != null) 'fileSize': uploaded.size,
      });

      var success = false;
      handleApiResponse(response, onSuccess: (sticker) async {
        success = true;
        // 新收藏置顶，与微信「最近添加在前」一致
        favorites.insert(0, sticker);
        showSuccess('sticker.added_favorite'.tr);
      });
      return success;
    } catch (e) {
      showError('sticker.add_failed'.tr);
      return false;
    }
  }

  /// 移除收藏的图片表情。
  Future<bool> removeFavorite(String stickerId) async {
    if (!ensureLoggedIn()) return false;
    final response =
        await apiService.removeFavoriteSticker(stickerId, userId.value);

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      favorites.removeWhere((s) => s.stickerId == stickerId);
      showSuccess('sticker.removed_favorite'.tr);
    });
    return success;
  }
}
