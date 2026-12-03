import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Road distance + ETA + polyline (OSRM public API — no key required).
class RouteResult {
  const RouteResult({
    required this.distanceMeters,
    required this.durationSeconds,
    required this.points,
  });

  final double distanceMeters;
  final int durationSeconds;
  final List<LatLng> points;

  int get durationMinutes {
    final mins = (durationSeconds / 60).ceil();
    return mins < 1 ? 1 : mins;
  }

  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters.round()} m';
    final km = distanceMeters / 1000;
    return '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
  }
}

class RouteService {
  const RouteService._();

  static Future<RouteResult?> fetchDrivingRoute({
    required LatLng from,
    required LatLng to,
  }) async {
    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson',
    );
    try {
      final res = await http.get(url).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['code']?.toString() != 'Ok') return null;
      final routes = json['routes'];
      if (routes is! List || routes.isEmpty) return null;
      final route = routes.first as Map<String, dynamic>;
      final distance = (route['distance'] as num?)?.toDouble() ?? 0;
      final duration = (route['duration'] as num?)?.round() ?? 0;
      final geometry = route['geometry'];
      final coords = geometry is Map ? geometry['coordinates'] : null;
      final points = <LatLng>[];
      if (coords is List) {
        for (final c in coords) {
          if (c is List && c.length >= 2) {
            points.add(
              LatLng(
                (c[1] as num).toDouble(),
                (c[0] as num).toDouble(),
              ),
            );
          }
        }
      }
      if (points.isEmpty) points.addAll([from, to]);
      return RouteResult(
        distanceMeters: distance,
        durationSeconds: duration,
        points: points,
      );
    } catch (e) {
      debugPrint('[RouteService] OSRM failed: $e');
      return null;
    }
  }
}
