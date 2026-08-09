import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import '../../../api/api_service.dart';

/// 选点结果。
class PickedLocation {
  const PickedLocation({
    required this.title,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  final String title;
  final String address;
  final double latitude;
  final double longitude;
}

/// 位置选点页(仿微信)：定位到当前位置 → 拖动地图(中心固定图钉) →
/// 「附近地点」列表(数据走服务端高德/OSM) → 选中发送。定位被拒仍可拖动/搜索。
class LocationPickerPage extends StatefulWidget {
  const LocationPickerPage({super.key});

  @override
  State<LocationPickerPage> createState() => _LocationPickerPageState();
}

class _Poi {
  _Poi(
      {required this.name,
      required this.address,
      required this.lat,
      required this.lng,
      this.distance});

  final String name;
  final String address;
  final double lat;
  final double lng;
  final int? distance;
}

class _LocationPickerPageState extends State<LocationPickerPage> {
  final MapController _mapController = MapController();
  final TextEditingController _keywordController = TextEditingController();

  /// 上海人民广场：定位失败时的初始视野（仅视野，不会被误发送）
  static const LatLng _fallbackCenter = LatLng(31.2304, 121.4737);

  List<_Poi> _pois = [];
  _Poi? _selected;
  bool _loading = true;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _locateAndLoad();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keywordController.dispose();
    super.dispose();
  }

  Future<void> _locateAndLoad() async {
    LatLng center = _fallbackCenter;
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
                locationSettings:
                    const LocationSettings(accuracy: LocationAccuracy.high))
            .timeout(const Duration(seconds: 6));
        center = LatLng(pos.latitude, pos.longitude);
      }
    } catch (_) {
      // 定位失败：保持回退视野，用户仍可手动拖动/搜索
    }
    if (!mounted) return;
    _mapController.move(center, 16);
    await _refreshAround();
  }

  Future<void> _refreshAround() async {
    final center = _mapController.camera.center;
    setState(() => _loading = true);
    try {
      final result = await ApiService.to.lbsPoiAround(
        center.latitude,
        center.longitude,
        keyword: _keywordController.text.trim().isEmpty
            ? null
            : _keywordController.text.trim(),
      );
      final list = (result.data as List?) ?? [];
      final pois = list
          .whereType<Map>()
          .map((m) => _Poi(
                name: m['name']?.toString() ?? '',
                address: m['address']?.toString() ?? '',
                lat: (m['lat'] as num?)?.toDouble() ?? 0,
                lng: (m['lng'] as num?)?.toDouble() ?? 0,
                distance: (m['distanceMeters'] as num?)?.toInt(),
              ))
          .where((p) => p.lat != 0 || p.lng != 0)
          .toList();
      if (!mounted) return;
      setState(() {
        _pois = pois;
        _selected = pois.isNotEmpty ? pois.first : null;
      });
    } catch (_) {
      if (mounted) setState(() => _pois = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onKeywordChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _refreshAround);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('map.pick_title'.tr),
        actions: [
          TextButton(
            onPressed: _selected == null
                ? null
                : () => Get.back(
                      result: PickedLocation(
                        title: _selected!.name,
                        address: _selected!.address.isEmpty
                            ? _selected!.name
                            : _selected!.address,
                        latitude: _selected!.lat,
                        longitude: _selected!.lng,
                      ),
                    ),
            child: Text('map.send'.tr),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              alignment: Alignment.center,
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _fallbackCenter,
                    initialZoom: 16,
                    onMapEvent: (event) {
                      if (event is MapEventMoveEnd) _refreshAround();
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.lucky.im',
                    ),
                  ],
                ),
                // 中心固定图钉：拖地图选点（微信同款交互）
                IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 36),
                    child: Icon(Icons.location_on,
                        size: 36, color: theme.colorScheme.primary),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 4,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: TextField(
                    controller: _keywordController,
                    onChanged: _onKeywordChanged,
                    decoration: InputDecoration(
                      hintText: 'map.search_placeholder'.tr,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _pois.isEmpty
                          ? Center(child: Text('map.no_poi'.tr))
                          : ListView.builder(
                              itemCount: _pois.length,
                              itemBuilder: (context, index) {
                                final poi = _pois[index];
                                final selected = identical(poi, _selected);
                                return ListTile(
                                  dense: true,
                                  selected: selected,
                                  title: Text(poi.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    "${poi.distance != null ? '${_fmtDistance(poi.distance!)} · ' : ''}${poi.address}",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: selected
                                      ? Icon(Icons.check_circle,
                                          color: theme.colorScheme.primary,
                                          size: 20)
                                      : null,
                                  onTap: () {
                                    setState(() => _selected = poi);
                                    _mapController.move(
                                        LatLng(poi.lat, poi.lng),
                                        _mapController.camera.zoom);
                                  },
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _fmtDistance(int meters) =>
      meters < 1000 ? '${meters}m' : '${(meters / 1000).toStringAsFixed(1)}km';
}
