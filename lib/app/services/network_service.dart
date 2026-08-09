import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:get/get.dart';

import '../../config/backend_reachability.dart';

/// 网络状态服务。
///
/// 此前项目**完全没有网络感知**：断网时既没有提示，也没有离线队列——用户在地铁里发的消息
/// 只会一条条变红，重连后还得手动一条条点重发。
///
/// 这里有两层「在线」：
/// 1. **链路在线**（[Connectivity]）：有没有连上 WiFi/蜂窝。这是必要不充分条件——
///    连着一个上不了网的 WiFi 时它仍然报「在线」。
/// 2. **后端可达**（[BackendReachability]）：网关的 health 探测。这才是能不能发消息的真实判据。
///
/// 只有两者都成立才算 [isOnline]。链路状态变化时会立刻复核后端可达性
/// （并强制刷新探测缓存，否则会读到断网前的旧结果）。
class NetworkService extends GetxService {
  static NetworkService get to => Get.find();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _recheckTimer;

  /// 后端是否可达（唯一对外的「能不能发消息」判据）
  final RxBool isOnline = true.obs;

  /// 链路是否连接（WiFi/蜂窝）——用于区分「没网」和「有网但后端挂了」
  final RxBool hasConnection = true.obs;

  /// 从离线恢复到在线时触发（离线队列据此冲刷）
  final _onlineRestored = StreamController<void>.broadcast();

  Stream<void> get onOnlineRestored => _onlineRestored.stream;

  /// 离线期间的周期性复核间隔。
  ///
  /// 链路事件不总是可靠（比如连上一个需要门户认证的 WiFi，链路报「已连接」但实际上不通），
  /// 所以离线时额外挂一个轮询兜底；在线时不轮询，避免白白耗电。
  static const Duration _offlineRecheckInterval = Duration(seconds: 10);

  @override
  void onInit() {
    super.onInit();
    _subscription =
        _connectivity.onConnectivityChanged.listen(_onConnectivityChanged);
    // 首次探测（不等结果，避免拖慢启动）
    unawaited(refresh());
  }

  @override
  void onClose() {
    _subscription?.cancel();
    _recheckTimer?.cancel();
    _onlineRestored.close();
    super.onClose();
  }

  Future<void> _onConnectivityChanged(List<ConnectivityResult> results) async {
    final connected = results.any((r) => r != ConnectivityResult.none);
    hasConnection.value = connected;

    if (!connected) {
      _setOnline(false);
      return;
    }

    // 链路刚恢复时，探测缓存里存的还是断网前的结果，必须强制刷新
    await refresh(force: true);
  }

  /// 复核后端可达性
  Future<bool> refresh({bool force = false}) async {
    if (force) {
      BackendReachability.invalidate();
    }
    final reachable =
        await BackendReachability.isReachable(forceRefresh: force);
    _setOnline(reachable);
    return reachable;
  }

  void _setOnline(bool online) {
    final was = isOnline.value;
    isOnline.value = online;

    if (online) {
      _recheckTimer?.cancel();
      _recheckTimer = null;
      // 只在「离线 → 在线」的边沿上广播，避免每次探测成功都触发一次冲刷
      if (!was) {
        Get.log('🌐 网络已恢复');
        _onlineRestored.add(null);
      }
      return;
    }

    if (was) Get.log('📴 网络已断开');
    _startOfflineRecheck();
  }

  void _startOfflineRecheck() {
    if (_recheckTimer != null) return;
    _recheckTimer = Timer.periodic(_offlineRecheckInterval, (_) {
      refresh(force: true);
    });
  }
}
