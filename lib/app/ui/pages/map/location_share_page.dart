import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import '../../../api/api_service.dart';

/// 实时位置共享页(仿微信「共享实时位置」)：本端持续定位并每 3s 上报,
/// 地图渲染房间全部在场成员;停止上报 15s 自动离场,退出即调 leave。
/// 实时坐标只存 im-lbs Redis 房间(TTL),不进消息库。
class LocationSharePage extends StatefulWidget {
  const LocationSharePage(
      {super.key, required this.sessionId, required this.ownerId});

  final String sessionId;
  final String ownerId;

  @override
  State<LocationSharePage> createState() => _LocationSharePageState();
}

class _Member {
  _Member({required this.userId, required this.lat, required this.lng});

  final String userId;
  final double lat;
  final double lng;
}

class _LocationSharePageState extends State<LocationSharePage> {
  final MapController _mapController = MapController();
  List<_Member> _members = [];
  Timer? _timer;
  StreamSubscription<Position>? _positionSub;
  Position? _lastPosition;
  bool _fitted = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        _positionSub = Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high, distanceFilter: 5),
        ).listen((pos) => _lastPosition = pos);
      }
    } catch (_) {
      // 定位不可用:退化为旁观者(仅拉取他人位置)
    }
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    _tick();
  }

  Future<void> _tick() async {
    try {
      final result = _lastPosition != null
          ? await ApiService.to.lbsShareUpdate(widget.sessionId,
              _lastPosition!.latitude, _lastPosition!.longitude)
          : await ApiService.to.lbsShareMembers(widget.sessionId);
      final list = (result.data as List?) ?? [];
      final members = list
          .whereType<Map>()
          .map((m) => _Member(
                userId: m['userId']?.toString() ?? '',
                lat: (m['lat'] as num?)?.toDouble() ?? 0,
                lng: (m['lng'] as num?)?.toDouble() ?? 0,
              ))
          .toList();
      if (!mounted) return;
      setState(() => _members = members);
      // 首批成员出现时缩放包住所有人
      if (!_fitted && members.isNotEmpty) {
        _fitted = true;
        final bounds = LatLngBounds.fromPoints(
            members.map((m) => LatLng(m.lat, m.lng)).toList());
        _mapController.fitCamera(CameraFit.bounds(
            bounds: bounds, padding: const EdgeInsets.all(60), maxZoom: 17));
      }
    } catch (_) {
      // 轮询失败下轮重试
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _positionSub?.cancel();
    // 尽力而为的显式离场;即使失败,15s 无上报也会被服务端剔除
    unawaited(ApiService.to
        .lbsShareLeave(widget.sessionId)
        .then((_) {}, onError: (_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('map.share_title'.tr),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text('map.share_exit'.tr,
                style: TextStyle(color: theme.colorScheme.error)),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: const MapOptions(
                initialCenter: LatLng(31.2304, 121.4737), initialZoom: 15),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.lucky.im',
              ),
              MarkerLayer(
                markers: _members
                    .map((m) => Marker(
                          point: LatLng(m.lat, m.lng),
                          width: 40,
                          height: 40,
                          alignment: Alignment.topCenter,
                          child: Icon(
                            Icons.location_on,
                            size: 36,
                            color: m.userId == widget.ownerId
                                ? Colors.green
                                : theme.colorScheme.primary,
                          ),
                        ))
                    .toList(),
              ),
            ],
          ),
          Positioned(
            left: 12,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.cardColor.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text('map.share_members'
                  .trParams({'count': '${_members.length}'})),
            ),
          ),
        ],
      ),
    );
  }
}
