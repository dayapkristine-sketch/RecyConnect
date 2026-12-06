import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cache/flutter_map_cache.dart';
import 'package:http/http.dart' as http;
import 'package:http_cache_file_store/http_cache_file_store.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

dynamic _mapTileStore;
String? _offlineTileDir;

/// Initializes a persistent tile cache so previously viewed map areas remain
/// available after the app restarts or the device loses connectivity.
Future<void> initializeOfflineMapCache() async {
  if (kIsWeb) return;
  try {
    final directory = await getApplicationDocumentsDirectory();
    _mapTileStore = FileCacheStore('${directory.path}/recyconnect_map_tiles');
    _offlineTileDir = '${directory.path}/recyconnect_offline_tiles';
  } catch (_) {
    // The map can still use the network provider if a local cache is
    // unavailable. Startup should not be blocked by an optional feature.
  }
}

/// OpenStreetMap tile layer. A real userAgentPackageName is required by the
/// OSM tile usage policy; change it to your app id.
TileLayer osmTileLayer({VoidCallback? onTileError}) => TileLayer(
  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  userAgentPackageName: 'com.onsdg.recyconnect',
  tileProvider: _OfflineFirstTileProvider(
    _mapTileStore == null
        ? NetworkTileProvider()
        : CachedTileProvider(
            store: _mapTileStore,
            maxStale: const Duration(days: 30),
          ),
  ),
  errorTileCallback: onTileError == null
      ? null
      : (tile, error, stackTrace) => onTileError(),
);

/// Attribution is required by OpenStreetMap's license.
///
/// A plain widget instead of flutter_map's attribution layers: the new
/// ExpandableAttributionLayer (flutter_map 8.4.0) caused a red-screen
/// assertion ("check that it really is our descendant").
Widget osmAttribution() => const _OsmAttribution();

class _OsmAttribution extends StatelessWidget {
  const _OsmAttribution();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: GestureDetector(
          onTap: () => launchUrl(
            Uri.parse('https://www.openstreetmap.org/copyright'),
            mode: LaunchMode.externalApplication,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                '© OpenStreetMap contributors',
                style: TextStyle(fontSize: 11, color: Colors.black87),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget pinIcon({Color color = Colors.red, double size = 44}) =>
    Icon(Icons.location_on, color: color, size: size);

/// Fallback message when the map cannot load (WBS 1.6.13).
class MapErrorBanner extends StatelessWidget {
  const MapErrorBanner({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.orange.shade800,
      borderRadius: BorderRadius.circular(12),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'This map area is not cached yet. Connect once to download it, then it will work offline.',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              child: const Text(
                'Retry',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Offline map download (for pickup areas without internet)
// ---------------------------------------------------------------------------

/// Uses tiles saved with [downloadOfflineArea] first, then the normal
/// (cached) network provider.
///
/// The inner providers (NetworkTileProvider, CachedTileProvider) only load
/// through `getImageWithCancelLoadingSupport`; calling their plain `getImage`
/// throws "A TileProvider that does not override supportsCancelLoading...".
/// So this wrapper forwards both paths and shares the inner headers
/// (User-Agent required by OpenStreetMap).
class _OfflineFirstTileProvider extends TileProvider {
  _OfflineFirstTileProvider(this.inner) : super(headers: inner.headers);
  final TileProvider inner;

  ImageProvider? _savedTile(TileCoordinates c) {
    final dir = _offlineTileDir;
    if (kIsWeb || dir == null) return null;
    final file = File('$dir/${c.z}/${c.x}/${c.y}.png');
    return file.existsSync() ? FileImage(file) : null;
  }

  @override
  bool get supportsCancelLoading => true;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final saved = _savedTile(coordinates);
    if (saved != null) return saved;
    return inner.supportsCancelLoading
        ? inner.getImageWithCancelLoadingSupport(
            coordinates,
            options,
            cancelLoading,
          )
        : inner.getImage(coordinates, options);
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final saved = _savedTile(coordinates);
    if (saved != null) return saved;
    return inner.supportsCancelLoading
        ? inner.getImageWithCancelLoadingSupport(
            coordinates,
            options,
            Completer<void>().future,
          )
        : inner.getImage(coordinates, options);
  }

  @override
  void dispose() {
    inner.dispose();
    super.dispose();
  }
}

bool get offlineMapsSupported => !kIsWeb;

int _tileX(double lon, int z) => ((lon + 180) / 360 * (1 << z)).floor();

int _tileY(double lat, int z) {
  final r = lat * math.pi / 180;
  return ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) /
          2 *
          (1 << z))
      .floor();
}

/// Saves the map tiles around [points] (a route) for zoom 13 to 17 so the
/// route guide works without internet. Small areas only, to respect the
/// OpenStreetMap tile usage policy. Returns how many tiles were saved.
Future<int> downloadOfflineArea(
  List<LatLng> points, {
  void Function(int done, int total)? onProgress,
}) async {
  final dir = _offlineTileDir;
  if (kIsWeb || dir == null || points.isEmpty) {
    throw UnsupportedError('Offline maps work in the Android/iOS app only.');
  }
  var minLat = points.first.latitude, maxLat = minLat;
  var minLng = points.first.longitude, maxLng = minLng;
  for (final p in points) {
    minLat = math.min(minLat, p.latitude);
    maxLat = math.max(maxLat, p.latitude);
    minLng = math.min(minLng, p.longitude);
    maxLng = math.max(maxLng, p.longitude);
  }
  // About 400 m of margin around the route.
  const pad = 0.004;
  minLat -= pad;
  maxLat += pad;
  minLng -= pad;
  maxLng += pad;

  final tiles = <(int, int, int)>[];
  for (var z = 13; z <= 17; z++) {
    final x1 = _tileX(minLng, z), x2 = _tileX(maxLng, z);
    final y1 = _tileY(maxLat, z), y2 = _tileY(minLat, z);
    for (var x = x1; x <= x2; x++) {
      for (var y = y1; y <= y2; y++) {
        tiles.add((z, x, y));
      }
    }
  }
  if (tiles.length > 600) {
    // Very long routes: skip the most detailed zoom level.
    tiles.removeWhere((t) => t.$1 == 17);
  }
  if (tiles.length > 600) {
    throw StateError(
      'This route is too long to download. Download it in parts, or open '
      'it once while online so the map is cached.',
    );
  }

  var done = 0;
  var saved = 0;
  final client = http.Client();
  try {
    for (final (z, x, y) in tiles) {
      final file = File('$dir/$z/$x/$y.png');
      if (!file.existsSync()) {
        final res = await client
            .get(
              Uri.parse('https://tile.openstreetmap.org/$z/$x/$y.png'),
              headers: const {
                'User-Agent': 'RecyConnect/1.1 (com.onsdg.recyconnect)',
              },
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          await file.parent.create(recursive: true);
          await file.writeAsBytes(res.bodyBytes);
          saved++;
        }
      } else {
        saved++;
      }
      done++;
      onProgress?.call(done, tiles.length);
    }
  } finally {
    client.close();
  }
  return saved;
}
