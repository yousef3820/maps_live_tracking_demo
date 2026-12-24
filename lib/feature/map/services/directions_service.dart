import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:http/http.dart' as http;

class RouteInfo {
  final List<LatLng> polylinePoints;
  final String distance;
  final String duration;
  final int? durationSeconds;

  const RouteInfo({
    required this.distance,
    required this.duration,
    required this.polylinePoints,
    this.durationSeconds,
  });
}

class DirectionsService {
  static const Duration _requestTimeout = Duration(seconds: 10);

  final String apiKey;
  final http.Client _client;

  DirectionsService({required this.apiKey, http.Client? client})
    : _client = client ?? http.Client();

  Future<RouteInfo?> getRoute(
    LatLng origin,
    LatLng destination, {
    String language = 'en',
  }) async {
    if (apiKey.isEmpty) {
      debugPrint('Directions skipped: MAPS_API_KEY is empty.');
      return null;
    }

    final url = Uri.https(
      'maps.googleapis.com',
      '/maps/api/directions/json',
      {
        'origin': '${origin.latitude},${origin.longitude}',
        'destination': '${destination.latitude},${destination.longitude}',
        'mode': 'driving',
        'departure_time': 'now',
        'alternatives': 'false',
        'language': language,
        'key': apiKey,
      },
    );

    try {
      final response = await _client.get(url).timeout(_requestTimeout);
      if (response.statusCode != 200) {
        debugPrint('Directions HTTP error: ${response.statusCode}');
        return null;
      }

      final data = json.decode(response.body) as Map<String, dynamic>;
      final status = data['status'];
      if (status != 'OK') {
        final msg = data['error_message'];
        debugPrint(
          'Directions error: $status${msg != null ? ' ($msg)' : ''}',
        );
        return null;
      }

      final routes = data['routes'] as List<dynamic>? ?? const [];
      if (routes.isEmpty) return null;

      final legs =
          (routes.first as Map<String, dynamic>)['legs'] as List<dynamic>? ??
          const [];
      if (legs.isEmpty) return null;

      // Decode every step's polyline instead of overview_polyline for road-accurate geometry.
      final allPoints = _decodeLegPolylines(legs);
      final firstLeg = legs.first as Map<String, dynamic>;
      final distanceMap = firstLeg['distance'] as Map<String, dynamic>?;
      final durationInTrafficMap =
          firstLeg['duration_in_traffic'] as Map<String, dynamic>?;
      final durationMap = firstLeg['duration'] as Map<String, dynamic>?;
      final durationSeconds =
          (durationInTrafficMap?['value'] as num?)?.toInt() ??
          (durationMap?['value'] as num?)?.toInt();

      return RouteInfo(
        distance: (distanceMap?['text'] as String?) ?? '',
        duration:
            (durationInTrafficMap?['text'] as String?) ??
            (durationMap?['text'] as String?) ??
            '',
        polylinePoints: allPoints,
        durationSeconds: durationSeconds,
      );
    } catch (e) {
      debugPrint('Directions error: $e');
    }
    return null;
  }

  List<LatLng> _decodeLegPolylines(List<dynamic> legs) {
    final allPoints = <LatLng>[];
    for (final legItem in legs) {
      final leg = legItem as Map<String, dynamic>;
      final steps = leg['steps'] as List<dynamic>? ?? const [];
      for (final stepItem in steps) {
        final step = stepItem as Map<String, dynamic>;
        final polyline = step['polyline'] as Map<String, dynamic>?;
        final encoded = polyline?['points'] as String?;
        if (encoded == null || encoded.isEmpty) continue;

        for (final p in PolylinePoints.decodePolyline(encoded)) {
          final point = LatLng(latitude: p.latitude, longitude: p.longitude);
          if (allPoints.isEmpty ||
              (point.latitude - allPoints.last.latitude).abs() > 1e-5 ||
              (point.longitude - allPoints.last.longitude).abs() > 1e-5) {
            allPoints.add(point);
          }
        }
      }
    }
    return allPoints;
  }
}
