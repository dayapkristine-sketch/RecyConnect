import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/recyclable_post.dart';
import '../../theme/app_theme.dart';
import '../../utils/launch_helper.dart';
import '../../widgets/header_background.dart';
import '../../widgets/osm_map.dart';
import '../../utils/friendly_error.dart';

/// Route guide from the collector / junk shop to the household's house.
///
/// * Draws the road route (OSRM, OpenStreetMap routing, no API key) with
///   direction arrows along it. If the routing service cannot be reached it
///   falls back to a straight line with arrows.
/// * Follows the collector's live GPS position and re-routes when they move.
/// * Shows the road distance and an estimated travel time.
class RouteMapPage extends StatefulWidget {
  const RouteMapPage({
    super.key,
    required this.from,
    required this.to,
    required this.title,
    this.fromIsReal = true,
    this.phone,
  });

  final LatLng from;
  final LatLng to;
  final String title;
  final bool fromIsReal;
  final String? phone;

  @override
  State<RouteMapPage> createState() => _RouteMapPageState();
}

class _RouteResult {
  const _RouteResult(this.points, this.meters, this.seconds, this.isRoad);
  final List<LatLng> points;
  final double meters;
  final double seconds;
  final bool isRoad;
}

class _RouteMapPageState extends State<RouteMapPage> {
  static const _distance = Distance();

  MapController _mapController = MapController();
  StreamSubscription<Position>? _positionSub;

  late LatLng _from = widget.from;
  LatLng? _routedFrom;
  _RouteResult? _route;
  bool _loadingRoute = true;
  bool _tileError = false;
  bool _following = false;
  int _mapVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadRoute();
    if (widget.fromIsReal) _startTracking();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    super.dispose();
  }

  void _startTracking() {
    try {
      _positionSub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 15, // metres before an update is sent
            ),
          ).listen(
            (pos) {
              if (!mounted) return;
              final here = LatLng(pos.latitude, pos.longitude);
              setState(() => _from = here);
              if (_following) _mapController.move(here, 17);
              // Re-route after moving 60 m away from where we last routed.
              final last = _routedFrom;
              if (last == null || _distance(last, here) > 60) _loadRoute();
            },
            onError: (Object _) {}, // keep the last known position
          );
    } catch (_) {
      // Location stream not available on this platform; keep static start.
    }
  }

  Future<void> _loadRoute() async {
    final start = _from;
    _routedFrom = start;
    if (mounted) setState(() => _loadingRoute = true);
    final road = await _fetchRoadRoute(start, widget.to);
    if (road != null) unawaited(_saveRoute(road));
    final result = road ?? await _savedRoute() ?? _straight(start);
    if (!mounted) return;
    setState(() {
      _route = result;
      _loadingRoute = false;
    });
  }

  // The last road route to this house is kept on the phone, so the guide
  // still works where there is no signal.
  String get _routeKey =>
      'route_${widget.to.latitude.toStringAsFixed(5)}_'
      '${widget.to.longitude.toStringAsFixed(5)}';

  Future<void> _saveRoute(_RouteResult r) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _routeKey,
        jsonEncode({
          'm': r.meters,
          's': r.seconds,
          'p': [
            for (final p in r.points) [p.latitude, p.longitude],
          ],
        }),
      );
    } catch (_) {}
  }

  Future<_RouteResult?> _savedRoute() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_routeKey);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final points = [
        for (final p in data['p'] as List<dynamic>)
          LatLng(
            ((p as List<dynamic>)[0] as num).toDouble(),
            (p[1] as num).toDouble(),
          ),
      ];
      return _RouteResult(
        points,
        (data['m'] as num).toDouble(),
        (data['s'] as num).toDouble(),
        true,
      );
    } catch (_) {
      return null;
    }
  }

  bool _downloading = false;
  double _downloadProgress = 0;

  Future<void> _downloadOffline() async {
    final messenger = ScaffoldMessenger.of(context);
    final points = [...?_route?.points, _from, widget.to];
    setState(() {
      _downloading = true;
      _downloadProgress = 0;
    });
    try {
      final saved = await downloadOfflineArea(
        points,
        onProgress: (done, total) {
          if (mounted) setState(() => _downloadProgress = done / total);
        },
      );
      final route = _route;
      if (route != null && route.isRoad) await _saveRoute(route);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Map saved for offline use ($saved map pieces). The route guide '
            'and your GPS location will work even without internet.',
          ),
        ),
      );
    } catch (error) {
      debugPrint('Map download failed: $error');
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not download the map: ${friendlyError(error)}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  _RouteResult _straight(LatLng start) {
    final meters = _distance(start, widget.to);
    // Rough tricycle / motorbike speed in town: 20 km/h.
    return _RouteResult(
      [start, widget.to],
      meters,
      meters / (20000 / 3600),
      false,
    );
  }

  Future<_RouteResult?> _fetchRoadRoute(LatLng a, LatLng b) async {
    if (_distance(a, b) < 30) return null;
    final uri = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${a.longitude},${a.latitude};${b.longitude},${b.latitude}'
      '?overview=full&geometries=geojson',
    );
    try {
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final routes = body['routes'] as List<dynamic>?;
      if (routes == null || routes.isEmpty) return null;
      final first = routes.first as Map<String, dynamic>;
      final coords =
          (first['geometry'] as Map<String, dynamic>)['coordinates']
              as List<dynamic>;
      final points = coords.map((c) {
        final pair = c as List<dynamic>;
        return LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble());
      }).toList();
      if (points.length < 2) return null;
      // Join the route to the exact start and end pins.
      points
        ..insert(0, a)
        ..add(b);
      return _RouteResult(
        points,
        (first['distance'] as num).toDouble(),
        (first['duration'] as num).toDouble(),
        true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Arrow markers spaced along the route, each rotated to point the way
  /// to go.
  List<Marker> _arrowMarkers(List<LatLng> points, Color color) {
    if (points.length < 2) return const [];
    double total = 0;
    for (var i = 1; i < points.length; i++) {
      total += _distance(points[i - 1], points[i]);
    }
    if (total < 20) return const [];
    // About 12 arrows, but never closer than 40 m apart.
    final spacing = math.max(40.0, total / 12);
    final markers = <Marker>[];
    double nextAt = spacing / 2;
    double walked = 0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final seg = _distance(a, b);
      if (seg <= 0) continue;
      while (walked + seg >= nextAt) {
        final t = (nextAt - walked) / seg;
        final at = LatLng(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t,
        );
        final bearing = _distance.bearing(a, b); // degrees from north
        markers.add(
          Marker(
            point: at,
            width: 22,
            height: 22,
            child: Transform.rotate(
              angle: bearing * math.pi / 180,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.5),
                ),
                child: Icon(Icons.navigation, size: 15, color: color),
              ),
            ),
          ),
        );
        nextAt += spacing;
      }
      walked += seg;
    }
    return markers;
  }

  String _eta(double seconds) {
    final minutes = (seconds / 60).ceil();
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }

  void _fitRoute() {
    final points = _route?.points ?? [_from, widget.to];
    setState(() => _following = false);
    if (_distance(_from, widget.to) < 50) {
      _mapController.move(widget.to, 17);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(50, 110, 50, 250),
      ),
    );
  }

  /// Rebuilds the map with a fresh controller. A MapController must never
  /// be shared by two FlutterMap widgets, or Flutter throws an assertion.
  void _retryMap() {
    final old = _mapController;
    setState(() {
      _tileError = false;
      _mapController = MapController();
      _mapVersion++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final routeColor = AppTheme.green;
    final route = _route;
    final points = route?.points ?? [_from, widget.to];
    final samePlace = _distance(widget.from, widget.to) < 50;
    final meters = route?.meters ?? _distance(_from, widget.to);
    final arrived = _distance(_from, widget.to) < 40;

    return Scaffold(
      appBar: HeaderAppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          FlutterMap(
            key: ValueKey(_mapVersion),
            mapController: _mapController,
            options: MapOptions(
              initialCenter: widget.to,
              initialZoom: 17,
              initialCameraFit: samePlace
                  ? null
                  : CameraFit.bounds(
                      bounds: LatLngBounds(widget.from, widget.to),
                      padding: const EdgeInsets.fromLTRB(50, 110, 50, 250),
                    ),
              // Keep north up so the arrows always match the screen.
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _following) {
                  setState(() => _following = false);
                }
              },
            ),
            children: [
              osmTileLayer(
                onTileError: () {
                  if (mounted && !_tileError) setState(() => _tileError = true);
                },
              ),
              PolylineLayer(
                polylines: [
                  // White casing under the line so it stands out on the map.
                  Polyline(points: points, strokeWidth: 9, color: Colors.white),
                  Polyline(
                    points: points,
                    strokeWidth: 5,
                    color: routeColor,
                    pattern: route != null && !route.isRoad
                        ? StrokePattern.dashed(segments: const [14, 8])
                        : const StrokePattern.solid(),
                  ),
                ],
              ),
              MarkerLayer(markers: _arrowMarkers(points, routeColor)),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _from,
                    width: 26,
                    height: 26,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(blurRadius: 6, color: Colors.black26),
                        ],
                      ),
                    ),
                  ),
                  Marker(
                    point: widget.to,
                    width: 48,
                    height: 48,
                    alignment: Alignment.topCenter,
                    child: pinIcon(),
                  ),
                ],
              ),
              osmAttribution(),
            ],
          ),
          if (_tileError)
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: MapErrorBanner(onRetry: _retryMap),
            ),
          Positioned(
            right: 16,
            top: _tileError ? 90 : 16,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'route-fit',
                  tooltip: 'Show whole route',
                  onPressed: _fitRoute,
                  child: const Icon(Icons.zoom_out_map),
                ),
                if (offlineMapsSupported) ...[
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: 'route-offline',
                    tooltip: 'Download map for offline use',
                    onPressed: _downloading ? null : _downloadOffline,
                    child: _downloading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              value: _downloadProgress == 0
                                  ? null
                                  : _downloadProgress,
                            ),
                          )
                        : const Icon(Icons.download_for_offline_outlined),
                  ),
                ],
                if (widget.fromIsReal) ...[
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: 'route-follow',
                    tooltip: 'Follow my location',
                    backgroundColor: _following ? AppTheme.green : null,
                    foregroundColor: _following ? Colors.white : null,
                    onPressed: () {
                      setState(() => _following = true);
                      _mapController.move(_from, 17);
                    },
                    child: const Icon(Icons.my_location),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.cardTheme.color ?? theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(blurRadius: 12, color: Colors.black26),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          arrived ? Icons.home_rounded : Icons.near_me,
                          color: AppTheme.brand(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            arrived
                                ? 'You have arrived at the household'
                                : '${fmtKm(meters / 1000)}'
                                      '${route != null ? ' • about ${_eta(route.seconds)}' : ''}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        if (_loadingRoute)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      route == null
                          ? 'Finding the best road route…'
                          : route.isRoad
                          ? 'Follow the arrows along the green road route.'
                          : 'Road route unavailable — the dashed arrow line '
                                'points straight to the house.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.muted(context),
                      ),
                    ),
                    if (!widget.fromIsReal) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Your location is unavailable, so the route starts '
                        'from Oroquieta City center.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted(context),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () =>
                                openOsmDirections(context, _from, widget.to),
                            icon: const Icon(Icons.directions),
                            label: const Text('Open in maps'),
                          ),
                        ),
                        if (widget.phone != null &&
                            widget.phone!.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () => callPhone(context, widget.phone!),
                            icon: const Icon(Icons.call),
                            label: const Text('Call'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
