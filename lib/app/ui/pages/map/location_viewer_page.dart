import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// 位置详情页：全屏地图 + 标记 + 导航（打开高德 web 导航，移动端会拉起 App）。
class LocationViewerPage extends StatelessWidget {
  const LocationViewerPage({
    super.key,
    required this.title,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  final String title;
  final String address;
  final double latitude;
  final double longitude;

  @override
  Widget build(BuildContext context) {
    final point = LatLng(latitude, longitude);
    return Scaffold(
      appBar: AppBar(title: Text('chat.location'.tr)),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              options: MapOptions(initialCenter: point, initialZoom: 16),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.lucky.im',
                ),
                MarkerLayer(markers: [
                  Marker(
                    point: point,
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: Icon(Icons.location_on,
                        size: 40, color: Theme.of(context).colorScheme.primary),
                  ),
                ]),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).hintColor)),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _navigate,
                    icon: const Icon(Icons.navigation_outlined, size: 18),
                    label: Text('map.navigate'.tr),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _navigate() {
    final uri = Uri.parse(
        'https://uri.amap.com/marker?position=$longitude,$latitude&name=${Uri.encodeComponent(title.isEmpty ? "位置" : title)}');
    launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
