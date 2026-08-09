import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../api/api_service.dart';

/// 附近的人。
///
/// 只在用户主动进入或刷新时获取并上报一次位置，不做后台持续定位。
class NearbyPeoplePage extends StatefulWidget {
  const NearbyPeoplePage({super.key});

  @override
  State<NearbyPeoplePage> createState() => _NearbyPeoplePageState();
}

class _NearbyPeoplePageState extends State<NearbyPeoplePage> {
  static const _radii = <double>[1000, 5000, 10000];

  double _radius = 5000;
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _people = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final position = await _currentPosition();
      final report = await ApiService.to.reportCurrentLocation(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      if (!report.isSuccess) throw StateError(report.message);

      final result = await ApiService.to.getNearbyPeople(radius: _radius);
      if (!result.isSuccess) throw StateError(result.message);
      if (!mounted) return;
      setState(() => _people = result.data ?? const []);
    } catch (error) {
      if (!mounted) return;
      final text = error.toString().replaceFirst('Bad state: ', '');
      setState(() {
        _people = const [];
        _error = text;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<Position> _currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('nearby.location_disabled'.tr);
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw StateError('nearby.permission_forever'.tr);
    }
    if (permission == LocationPermission.denied) {
      throw StateError('permission.denied'.tr);
    }

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.themed.pageBackground,
      appBar: AppBar(
        title: Text('nearby.title'.tr),
        actions: [
          PopupMenuButton<double>(
            initialValue: _radius,
            tooltip: 'nearby.radius'.tr,
            onSelected: (value) {
              setState(() => _radius = value);
              _refresh();
            },
            itemBuilder: (_) => _radii
                .map((value) => PopupMenuItem(
                      value: value,
                      child: Text('nearby.radius_km'
                          .trParams({'value': '${value ~/ 1000}'})),
                    ))
                .toList(),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _people.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
          Icon(Icons.location_off_rounded,
              size: 52, color: AppColors.themed.textHint),
          const SizedBox(height: AppSizes.spacing16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing32),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.themed.textSecondary),
            ),
          ),
          TextButton(onPressed: _refresh, child: Text('retry'.tr)),
        ],
      );
    }
    if (_people.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.3),
          Icon(Icons.people_outline_rounded,
              size: 52, color: AppColors.themed.textHint),
          const SizedBox(height: AppSizes.spacing16),
          Center(
            child: Text('nearby.empty'.tr,
                style: TextStyle(color: AppColors.themed.textSecondary)),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _people.length + 1,
      separatorBuilder: (_, __) =>
          Divider(height: 1, indent: 72, color: AppColors.themed.divider),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.all(AppSizes.spacing16),
            child: Text(
              'nearby.privacy_hint'.tr,
              style: TextStyle(
                fontSize: AppSizes.font12,
                color: AppColors.themed.textSecondary,
              ),
            ),
          );
        }
        final person = _people[index - 1];
        final userId = person['userId']?.toString() ?? '';
        final distance = (person['distance'] as num?)?.toDouble();
        return ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
          title: Text(userId),
          subtitle: Text(_formatDistance(distance)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: userId.isEmpty
              ? null
              : () => Get.toNamed(
                    '${Routes.HOME}${Routes.FRIEND_PROFILE}',
                    arguments: {'userId': userId},
                  ),
        );
      },
    );
  }

  String _formatDistance(double? meters) {
    if (meters == null) return 'nearby.distance_unknown'.tr;
    if (meters < 1000) {
      return 'nearby.distance_m'.trParams({'value': meters.round().toString()});
    }
    return 'nearby.distance_km'
        .trParams({'value': (meters / 1000).toStringAsFixed(1)});
  }
}
