import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

/// RecyConnect needs location to work properly (pickup pins, route guide,
/// nearby junk shops). This bar appears at the top of the dashboard while
/// location is off or not allowed, with a button that fixes it.
class LocationRequiredBanner extends StatefulWidget {
  const LocationRequiredBanner({super.key});

  @override
  State<LocationRequiredBanner> createState() => _LocationRequiredBannerState();
}

class _LocationRequiredBannerState extends State<LocationRequiredBanner>
    with WidgetsBindingObserver {
  String? _problem; // null = location is fine
  bool _serviceOff = false;
  bool _deniedForever = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check(ask: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check after the user comes back from the phone settings.
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check({bool ask = false}) async {
    try {
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      var permission = await Geolocator.checkPermission();
      if (ask && permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      setState(() {
        _serviceOff = !serviceOn && !kIsWeb;
        _deniedForever = permission == LocationPermission.deniedForever;
        if (_serviceOff) {
          _problem =
              'Location is turned off. Turn it on to use maps and the '
              'route guide.';
        } else if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          _problem =
              'RecyConnect needs location permission for pickup '
              'locations and the route guide.';
        } else {
          _problem = null;
        }
      });
    } catch (_) {
      // Platforms without location support simply show no banner.
    }
  }

  Future<void> _fix() async {
    if (_serviceOff) {
      await Geolocator.openLocationSettings();
    } else if (_deniedForever) {
      await Geolocator.openAppSettings();
    } else {
      await Geolocator.requestPermission();
    }
    unawaited(Future<void>.delayed(const Duration(seconds: 1), _check));
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    if (problem == null) return const SizedBox.shrink();
    return Material(
      color: Colors.red.shade700,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              const Icon(Icons.location_off, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  problem,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: _fix,
                child: Text(
                  _serviceOff ? 'Turn on' : 'Allow',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
