import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:maps_live_tracking_demo/core/constants.dart';
import 'package:maps_live_tracking_demo/feature/map/model/place_result.dart';
import 'package:maps_live_tracking_demo/feature/map/services/directions_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/location_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/place_service.dart';
import 'package:material_ui/material_ui.dart';

class MapState {
  final LatLng? currentLocation;
  final LatLng? destination;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final RouteInfo? routeInfo;
  final bool isLoading;
  final bool isDriving;
  final String? error;
  final String remainingDistance;
  final String remainingDuration;

  const MapState({
    this.currentLocation,
    this.destination,
    this.markers = const {},
    this.polylines = const {},
    this.routeInfo,
    this.isLoading = false,
    this.isDriving = false,
    this.error,
    this.remainingDistance = '',
    this.remainingDuration = '',
  });

  MapState copyWith({
    LatLng? currentLocation,
    LatLng? destination,
    Set<Marker>? markers,
    Set<Polyline>? polylines,
    RouteInfo? routeInfo,
    bool? isLoading,
    bool? isDriving,
    String? error,
    bool clearDestination = false,
    bool clearRouteInfo = false,
    String? remainingDistance,
    String? remainingDuration,
  }) => MapState(
    currentLocation: currentLocation ?? this.currentLocation,
    destination: clearDestination ? null : (destination ?? this.destination),
    markers: markers ?? this.markers,
    polylines: polylines ?? this.polylines,
    routeInfo: clearRouteInfo ? null : (routeInfo ?? this.routeInfo),
    isLoading: isLoading ?? this.isLoading,
    isDriving: isDriving ?? this.isDriving,
    error: error,
    remainingDistance: remainingDistance ?? this.remainingDistance,
    remainingDuration: remainingDuration ?? this.remainingDuration,
  );
}

class MapNotifier extends Notifier<MapState> {
  static const Duration _routeAnimationDuration = Duration(seconds: 30);
  static const int _tickMs = 33;
  static final RegExp _nonNumericRegex = RegExp(r'[^0-9.]');
  static final RegExp _hourRegex = RegExp(r'(\d+)\s*hour');
  static final RegExp _minRegex = RegExp(r'(\d+)\s*min');

  GoogleMapController? _mapController;
  Timer? _animationTimer;
  BitmapDescriptor? _carIcon;
  final Map<(int, String), BitmapDescriptor> _markerIconCache = {};

  PlacesService get _placeService => ref.read(placeServiceProvider);
  LocationService get _locationService => ref.read(locationServiceProvider);
  DirectionsService get _directionsService => ref.read(directionsServiceProvider);

  @override
  MapState build() {
    ref.onDispose(() => _animationTimer?.cancel());
    return const MapState();
  }

  void setController(GoogleMapController controller) {
    _mapController = controller;
  }

  Future<void> fetchCurrentLocation() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final latLng = await _locationService.getCurrentLocation();
      if (!ref.mounted) return;
      if (latLng == null) {
        state = state.copyWith(isLoading: false, error: 'Location unavailable');
        return;
      }

      final marker = await _buildMarker(
        id: 'current',
        position: latLng,
        color: Colors.blue,
        label: 'You',
      );
      if (!ref.mounted) return;

      state = state.copyWith(
        currentLocation: latLng,
        isLoading: false,
        markers: _markersWith(marker),
      );

      _animateTo(latLng);
    } catch (e) {
      debugPrint('fetchCurrentLocation error: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Could not get current location',
      );
    }
  }

  Future<void> selectDestination(PlaceResult place, {String? sessionToken}) {
    return selectDestinationByPlaceId(
      place.placeId,
      label: place.description,
      sessionToken: sessionToken,
    );
  }

  /// Resolves [placeId] via Places API and routes from current location.
  Future<void> selectDestinationByPlaceId(
    String placeId, {
    String label = 'Selected place',
    String? sessionToken,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final latLng = await _placeService.getLatLng(
        placeId,
        sessionToken: sessionToken,
      );
      if (!ref.mounted) return;
      if (latLng == null) {
        state = state.copyWith(
          isLoading: false,
          error: 'Could not resolve place',
        );
        return;
      }

      await selectDestinationAt(latLng, label: label);
    } catch (e) {
      debugPrint('selectDestinationByPlaceId error: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Could not resolve place',
      );
    }
  }

  /// Sets a destination pin at [latLng] and draws a route from current location.
  Future<void> selectDestinationAt(
    LatLng latLng, {
    String label = 'Pinned location',
  }) async {
    debugPrint('selectDestinationAt: $latLng ($label)');
    state = state.copyWith(isLoading: true, error: null);
    try {
      final destMarker = await _buildMarker(
        id: 'destination',
        position: latLng,
        color: Colors.red,
        label: label,
      );
      if (!ref.mounted) return;

      state = state.copyWith(
        destination: latLng,
        markers: _markersWith(destMarker),
        isLoading: false,
      );

      if (state.currentLocation == null) {
        await fetchCurrentLocation();
        if (!ref.mounted) return;
      }

      final origin = state.currentLocation;
      if (origin != null) {
        await _drawRoute(origin, latLng);
      } else {
        _animateTo(latLng);
      }
    } catch (e) {
      debugPrint('selectDestinationAt error: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Could not select destination',
      );
    }
  }

  Future<void> _drawRoute(LatLng origin, LatLng destination) async {
    _animationTimer?.cancel();
    state = state.copyWith(
      isLoading: true,
      isDriving: false,
      remainingDistance: '',
      remainingDuration: '',
      markers: _markersWithout(const {'moving'}),
    );
    final routeInfo = await _directionsService.getRoute(origin, destination);
    if (!ref.mounted) return;
    if (routeInfo == null) {
      state = state.copyWith(isLoading: false, error: 'Could not fetch route');
      return;
    }
    final polyLine = Polyline(
      polylineId: const PolylineId('route'),
      points: routeInfo.polylinePoints,
      color: Colors.blue,
      width: 5,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
    );

    state = state.copyWith(
      polylines: {polyLine},
      routeInfo: routeInfo,
      isLoading: false,
      isDriving: false,
    );

    _fitCameraToRoute(routeInfo.polylinePoints);
  }

  Future<void> startDrive() async {
    final points = state.routeInfo?.polylinePoints;
    if (points == null || points.length < 2) return;

    final carIcon = await _buildCarIcon();
    if (!ref.mounted) return;

    final activePoints = state.routeInfo?.polylinePoints;
    if (activePoints == null || activePoints.length < 2) return;

    state = state.copyWith(isDriving: true);
    _animateMarkerAlongRoute(activePoints, carIcon);
  }

  void stopDrive() {
    _animationTimer?.cancel();
    state = state.copyWith(isDriving: false);
  }

  void clearRoute() {
    _animationTimer?.cancel();
    state = state.copyWith(
      clearDestination: true,
      polylines: const {},
      clearRouteInfo: true,
      isDriving: false,
      remainingDistance: '',
      remainingDuration: '',
      markers: _markersWithout(const {'destination', 'moving'}),
    );
  }

  Set<Marker> _markersWith(Marker marker) => {
    ...state.markers.where((m) => m.markerId != marker.markerId),
    marker,
  };

  Set<Marker> _markersWithout(Set<String> ids) =>
      state.markers.where((m) => !ids.contains(m.markerId.value)).toSet();

  void _fitCameraToRoute(List<LatLng> points) {
    if (points.isEmpty) return;
    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;

    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    _mapController?.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        AppConstants.routeZoomPadding,
      ),
    );
  }

  void _animateMarkerAlongRoute(
    List<LatLng> points,
    BitmapDescriptor carIcon,
  ) {
    _animationTimer?.cancel();
    if (points.length < 2) return;

    double totalLength = 0;
    for (int i = 0; i < points.length - 1; i++) {
      totalLength += _distanceBetweenPoints(points[i], points[i + 1]);
    }
    if (totalLength <= 0) {
      state = state.copyWith(isDriving: false);
      return;
    }

    final progress = <double>[0];
    double accumulated = 0;
    for (int i = 1; i < points.length; i++) {
      accumulated += _distanceBetweenPoints(points[i - 1], points[i]);
      progress.add(accumulated / totalLength);
    }

    final totalMs = _routeAnimationDuration.inMilliseconds;
    final totalDistanceKm = _parseDistance(state.routeInfo?.distance);
    final totalDurationMin = _parseDuration(state.routeInfo?.duration);

    int elapsed = 0;
    int segIndex = 0;
    String lastDistance = '';
    String lastDuration = '';

    _animationTimer = Timer.periodic(const Duration(milliseconds: _tickMs), (
      timer,
    ) {
      if (!ref.mounted) {
        timer.cancel();
        return;
      }

      elapsed += _tickMs;
      if (elapsed >= totalMs) {
        timer.cancel();
        final finalMarker = _buildMovingMarker(
          points.last,
          _bearing(points[points.length - 2], points.last),
          carIcon,
        );
        state = state.copyWith(
          isDriving: false,
          remainingDistance: '',
          remainingDuration: '',
          markers: _markersWith(finalMarker),
        );
        return;
      }

      final t = elapsed / totalMs;
      while (segIndex < progress.length - 2 && t > progress[segIndex + 1]) {
        segIndex++;
      }

      final segStart = progress[segIndex];
      final segEnd = progress[segIndex + 1];
      final segT = segEnd > segStart
          ? (t - segStart) / (segEnd - segStart)
          : 0.0;

      final from = points[segIndex];
      final to = points[segIndex + 1];
      final pos = LatLng(
        from.latitude + (to.latitude - from.latitude) * segT,
        from.longitude + (to.longitude - from.longitude) * segT,
      );
      final heading = _bearing(from, to);

      final remaining = 1.0 - t;
      final remainingDist = totalDistanceKm * remaining;
      final remainingDur = totalDurationMin * remaining;

      final nextDistance = remainingDist < 1
          ? '${(remainingDist * 1000).toStringAsFixed(1)}m'
          : '${remainingDist.toStringAsFixed(1)} km';
      final nextDuration = remainingDur > 60
          ? '${(remainingDur / 60).toStringAsFixed(1)} hr'
          : '${remainingDur.toStringAsFixed(0)} min';

      final metricsChanged =
          nextDistance != lastDistance || nextDuration != lastDuration;
      if (metricsChanged) {
        lastDistance = nextDistance;
        lastDuration = nextDuration;
      }

      final movingMarker = _buildMovingMarker(pos, heading, carIcon);
      state = state.copyWith(
        markers: _markersWith(movingMarker),
        remainingDistance: metricsChanged ? nextDistance : null,
        remainingDuration: metricsChanged ? nextDuration : null,
      );

      if (totalDistanceKm >= 20) {
        _mapController?.moveCamera(CameraUpdate.newLatLng(pos));
      } else {
        _mapController?.moveCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: pos,
              zoom: 15.5,
              tilt: 45.0,
              bearing: heading,
            ),
          ),
        );
      }
    });
  }

  Marker _buildMovingMarker(
    LatLng pos,
    double heading,
    BitmapDescriptor carIcon,
  ) {
    return Marker(
      markerId: const MarkerId('moving'),
      position: pos,
      rotation: heading,
      anchor: const Offset(0.5, 0.5),
      flat: true,
      icon: carIcon,
      zIndexInt: 2,
    );
  }

  double _parseDistance(String? text) {
    if (text == null || text.isEmpty) return 0;
    // Handles "12.3 km" or "800 m"
    final value = double.tryParse(text.replaceAll(_nonNumericRegex, '')) ?? 0;
    return text.contains('m') && !text.contains('km')
        ? value / 1000 // convert metres -> km
        : value;
  }

  double _parseDuration(String? text) {
    if (text == null || text.isEmpty) return 0;
    // Handles "1 hour 20 mins", "45 mins", "2 hours"
    double total = 0;
    final hourMatch = _hourRegex.firstMatch(text);
    final minMatch = _minRegex.firstMatch(text);
    if (hourMatch != null) total += double.parse(hourMatch.group(1)!) * 60;
    if (minMatch != null) total += double.parse(minMatch.group(1)!);
    return total;
  }

  double _bearing(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final dlng = (to.longitude - from.longitude) * math.pi / 180;

    final y = math.sin(dlng) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dlng);

    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  double _distanceBetweenPoints(LatLng a, LatLng b) {
    final dlat = a.latitude - b.latitude;
    final dLng = a.longitude - b.longitude;
    return math.sqrt(dlat * dlat + dLng * dLng);
  }

  void _animateTo(LatLng target) {
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: target, zoom: AppConstants.defaultZoom),
      ),
    );
  }

  Future<Marker> _buildMarker({
    required String id,
    required LatLng position,
    required Color color,
    required String label,
  }) async {
    BitmapDescriptor icon;
    try {
      icon =
          await _createMarkerBitmap(color: color, label: label) ??
          BitmapDescriptor.defaultMarkerWithHue(HSLColor.fromColor(color).hue);
    } catch (e) {
      debugPrint('_createMarkerBitmap error: $e');
      icon = BitmapDescriptor.defaultMarkerWithHue(
        HSLColor.fromColor(color).hue,
      );
    }
    return Marker(
      markerId: MarkerId(id),
      position: position,
      anchor: const Offset(0.5, 0.5),
      icon: icon,
      infoWindow: InfoWindow(title: label),
    );
  }

  Future<BitmapDescriptor?> _createMarkerBitmap({
    required Color color,
    required String label,
  }) async {
    final glyph = label.isNotEmpty ? label[0].toUpperCase() : '•';
    final cacheKey = (color.toARGB32(), glyph);
    final cached = _markerIconCache[cacheKey];
    if (cached != null) return cached;

    const size = 56.0;
    const strokeWidth = 5.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const center = Offset(size / 2, size / 2);

    canvas.drawCircle(
      center,
      size / 2 - strokeWidth / 2,
      Paint()..color = color,
    );
    canvas.drawCircle(
      center,
      size / 2 - strokeWidth / 2,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    final textPainter = TextPainter(
      text: TextSpan(
        text: glyph,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    textPainter.paint(
      canvas,
      Offset(
        size / 2 - textPainter.width / 2,
        size / 2 - textPainter.height / 2,
      ),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    if (bytes == null) return null;

    final descriptor = BitmapDescriptor.bytes(
      bytes.buffer.asUint8List(),
      width: 26,
      height: 26,
    );
    _markerIconCache[cacheKey] = descriptor;
    return descriptor;
  }

  // Car icon for moving marker
  Future<BitmapDescriptor> _buildCarIcon() async {
    if (_carIcon != null) return _carIcon!;

    const size = 96.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final shadowPaint = Paint()
      ..color = Colors.black38
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final tirePaint = Paint()..color = const Color(0xFF1F2937);
    final bodyPaint = Paint()..color = const Color(0xFF1A73E8);
    final bodyBorderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final roofPaint = Paint()..color = const Color(0xFF4285F4);
    final glassPaint = Paint()..color = const Color(0xFF1E293B);
    final headlightPaint = Paint()..color = const Color(0xFFFFF9C4);
    final taillightPaint = Paint()..color = const Color(0xFFEF4444);

    // Top-down car layers: shadow, tucked tires, chassis, glass/roof, lights.
    final layers = [
      (const Rect.fromLTWH(28, 12, 44, 76), 14.0, shadowPaint),
      (const Rect.fromLTWH(22, 22, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(66, 22, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(22, 58, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(66, 58, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(26, 10, 44, 76), 14.0, bodyPaint),
      (const Rect.fromLTWH(26, 10, 44, 76), 14.0, bodyBorderPaint),
      (const Rect.fromLTWH(31, 24, 34, 18), 6.0, glassPaint),
      (const Rect.fromLTWH(33, 40, 30, 22), 6.0, roofPaint),
      (const Rect.fromLTWH(33, 64, 30, 10), 4.0, glassPaint),
      (const Rect.fromLTWH(31, 12, 9, 4), 2.0, headlightPaint),
      (const Rect.fromLTWH(56, 12, 9, 4), 2.0, headlightPaint),
      (const Rect.fromLTWH(31, 81, 9, 3.5), 1.5, taillightPaint),
      (const Rect.fromLTWH(56, 81, 9, 3.5), 1.5, taillightPaint),
    ];

    for (final (rect, radius, paint) in layers) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        paint,
      );
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    _carIcon = BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      width: 30,
      height: 30,
    );
    return _carIcon!;
  }
}

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final placeServiceProvider = Provider(
  (ref) => PlacesService(
    apiKey: AppConstants.apiKey,
    client: ref.watch(httpClientProvider),
  ),
);

final directionsServiceProvider = Provider(
  (ref) => DirectionsService(
    apiKey: AppConstants.apiKey,
    client: ref.watch(httpClientProvider),
  ),
);

final locationServiceProvider = Provider((_) => LocationService());

final mapProvider = NotifierProvider<MapNotifier, MapState>(MapNotifier.new);
