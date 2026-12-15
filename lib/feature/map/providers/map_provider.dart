import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:maps_live_tracking_demo/core/constants.dart';
import 'package:maps_live_tracking_demo/feature/map/model/ambulance.dart';
import 'package:maps_live_tracking_demo/feature/map/model/place_result.dart';
import 'package:maps_live_tracking_demo/feature/map/services/directions_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/location_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/place_service.dart';
import 'package:material_ui/material_ui.dart';

class MapState {
  final LatLng? currentLocation;
  final LatLng? destination;
  final List<Ambulance> ambulances;
  final List<AmbulanceRouteOption> routeOptions;
  final Ambulance? assignedAmbulance;
  final DispatchStatus dispatchStatus;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final RouteInfo? routeInfo;
  final bool trafficEnabled;
  final bool isLoading;
  final bool isDriving;
  final String? error;
  final String remainingDistance;
  final String remainingDuration;

  const MapState({
    this.currentLocation,
    this.destination,
    this.ambulances = const [],
    this.routeOptions = const [],
    this.assignedAmbulance,
    this.dispatchStatus = DispatchStatus.idle,
    this.markers = const {},
    this.polylines = const {},
    this.routeInfo,
    this.trafficEnabled = true,
    this.isLoading = false,
    this.isDriving = false,
    this.error,
    this.remainingDistance = '',
    this.remainingDuration = '',
  });

  MapState copyWith({
    LatLng? currentLocation,
    LatLng? destination,
    List<Ambulance>? ambulances,
    List<AmbulanceRouteOption>? routeOptions,
    Ambulance? assignedAmbulance,
    DispatchStatus? dispatchStatus,
    Set<Marker>? markers,
    Set<Polyline>? polylines,
    RouteInfo? routeInfo,
    bool? trafficEnabled,
    bool? isLoading,
    bool? isDriving,
    String? error,
    bool clearDestination = false,
    bool clearAssignedAmbulance = false,
    bool clearRouteInfo = false,
    String? remainingDistance,
    String? remainingDuration,
  }) => MapState(
    currentLocation: currentLocation ?? this.currentLocation,
    destination: clearDestination ? null : (destination ?? this.destination),
    ambulances: ambulances ?? this.ambulances,
    routeOptions: routeOptions ?? this.routeOptions,
    assignedAmbulance: clearAssignedAmbulance
        ? null
        : (assignedAmbulance ?? this.assignedAmbulance),
    dispatchStatus: dispatchStatus ?? this.dispatchStatus,
    markers: markers ?? this.markers,
    polylines: polylines ?? this.polylines,
    routeInfo: clearRouteInfo ? null : (routeInfo ?? this.routeInfo),
    trafficEnabled: trafficEnabled ?? this.trafficEnabled,
    isLoading: isLoading ?? this.isLoading,
    isDriving: isDriving ?? this.isDriving,
    error: error,
    remainingDistance: remainingDistance ?? this.remainingDistance,
    remainingDuration: remainingDuration ?? this.remainingDuration,
  );
}

class MapNotifier extends Notifier<MapState> {
  static const Duration _routeAnimationDuration = Duration(seconds: 30);
  static const int _tickMs = 100;
  static const int _cameraFollowEveryTicks = 5;
  static const int _polylineUpdateEveryTicks = 3;
  static final RegExp _nonNumericRegex = RegExp(r'[^0-9.]');
  static final RegExp _hourRegex = RegExp(r'(\d+)\s*hour');
  static final RegExp _minRegex = RegExp(r'(\d+)\s*min');

  GoogleMapController? _mapController;
  Timer? _animationTimer;
  List<Ambulance> _initialAmbulances = const [];
  final Map<AmbulanceStatus, BitmapDescriptor> _ambulanceIconCache = {};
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

      final currentMarker = await _buildMarker(
        id: 'current',
        position: latLng,
        color: Colors.blue,
        label: 'You',
      );
      if (!ref.mounted) return;

      var ambulances = state.ambulances;
      var markers = _markersWith(currentMarker);
      if (ambulances.isEmpty) {
        ambulances = _seedAmbulances(latLng);
        _initialAmbulances = ambulances;
        markers = await _mergeAmbulanceMarkers(markers, ambulances);
        if (!ref.mounted) return;
      }

      state = state.copyWith(
        currentLocation: latLng,
        ambulances: ambulances,
        isLoading: false,
        markers: markers,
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

  /// Sets a custom pickup location from autocomplete search.
  Future<void> selectDestination(PlaceResult place, {String? sessionToken}) {
    return selectDestinationByPlaceId(
      place.placeId,
      label: place.description,
      sessionToken: sessionToken,
    );
  }

  /// Resolves [placeId] via Places API and sets it as the pickup pin.
  Future<void> selectDestinationByPlaceId(
    String placeId, {
    String label = 'Selected pickup',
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

  /// Drops a custom pickup pin at [latLng] (cancels any prior dispatch).
  Future<void> selectDestinationAt(
    LatLng latLng, {
    String label = 'Pickup location',
  }) async {
    debugPrint('selectDestinationAt: $latLng ($label)');
    _animationTimer?.cancel();
    state = state.copyWith(
      isLoading: true,
      isDriving: false,
      error: null,
      polylines: const {},
      routeOptions: const [],
      clearRouteInfo: true,
      clearAssignedAmbulance: true,
      dispatchStatus: DispatchStatus.idle,
      remainingDistance: '',
      remainingDuration: '',
    );

    try {
      final pickupMarker = await _buildMarker(
        id: 'destination',
        position: latLng,
        color: Colors.red,
        label: label,
      );
      if (!ref.mounted) return;

      final resetAmbulances = _initialAmbulances.isNotEmpty
          ? _initialAmbulances
          : state.ambulances;
      final markers = await _mergeAmbulanceMarkers(
        _markersWith(pickupMarker),
        resetAmbulances,
      );
      if (!ref.mounted) return;

      state = state.copyWith(
        destination: latLng,
        ambulances: resetAmbulances,
        markers: markers,
        isLoading: false,
      );

      _animateTo(latLng);
    } catch (e) {
      debugPrint('selectDestinationAt error: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Could not set pickup location',
      );
    }
  }

  void toggleTraffic() {
    state = state.copyWith(trafficEnabled: !state.trafficEnabled);
  }

  /// Finds the top 3 nearest available ambulances with live traffic ETAs for user selection.
  Future<void> requestNearestAmbulance() async {
    _animationTimer?.cancel();

    var pickup = state.destination ?? state.currentLocation;
    if (pickup == null) {
      await fetchCurrentLocation();
      if (!ref.mounted) return;
      pickup = state.destination ?? state.currentLocation;
      if (pickup == null) {
        state = state.copyWith(
          dispatchStatus: DispatchStatus.idle,
          isLoading: false,
          error: 'Location unavailable',
        );
        return;
      }
    }

    final available = state.ambulances
        .where((a) => a.status == AmbulanceStatus.available)
        .toList();
    if (available.isEmpty) {
      state = state.copyWith(
        dispatchStatus: DispatchStatus.idle,
        isLoading: false,
        error: 'No available ambulances nearby',
      );
      return;
    }

    state = state.copyWith(
      dispatchStatus: DispatchStatus.searching,
      isLoading: true,
      isDriving: false,
      routeOptions: const [],
      error: null,
      remainingDistance: '',
      remainingDuration: '',
    );

    // Stage 1: rank available units by straight-line distance.
    available.sort((a, b) {
      final distA = Geolocator.distanceBetween(
        a.position.latitude,
        a.position.longitude,
        pickup!.latitude,
        pickup.longitude,
      );
      final distB = Geolocator.distanceBetween(
        b.position.latitude,
        b.position.longitude,
        pickup.latitude,
        pickup.longitude,
      );
      return distA.compareTo(distB);
    });

    // Stage 2: fetch live traffic-aware routes in parallel for top 3 closest units.
    final candidates = available.take(3).toList();
    final routes = await Future.wait(
      candidates.map((unit) => _directionsService.getRoute(unit.position, pickup!)),
    );
    if (!ref.mounted) return;

    final options = <AmbulanceRouteOption>[];
    for (int i = 0; i < candidates.length; i++) {
      final route = routes[i];
      if (route == null || route.polylinePoints.isEmpty) continue;
      final durationMinutes = route.durationSeconds != null
          ? route.durationSeconds! / 60.0
          : _parseDuration(route.duration);
      options.add(
        AmbulanceRouteOption(
          ambulance: candidates[i],
          routeInfo: route,
          durationMinutes: durationMinutes,
        ),
      );
    }

    if (options.isEmpty) {
      state = state.copyWith(
        dispatchStatus: DispatchStatus.idle,
        isLoading: false,
        error: 'Could not fetch routes to pickup',
      );
      return;
    }

    options.sort((a, b) => a.durationMinutes.compareTo(b.durationMinutes));

    state = state.copyWith(routeOptions: options);
    await _applyPreviewOption(options.first, options);
  }

  /// Previews [ambulanceId]'s route while in [DispatchStatus.selecting].
  Future<void> selectAmbulanceOption(String ambulanceId) async {
    if (state.dispatchStatus != DispatchStatus.selecting) return;
    final option = state.routeOptions
        .where((o) => o.ambulance.id == ambulanceId)
        .firstOrNull;
    if (option == null) return;
    await _applyPreviewOption(option, state.routeOptions);
  }

  Future<void> _applyPreviewOption(
    AmbulanceRouteOption option,
    List<AmbulanceRouteOption> allOptions,
  ) async {
    final optionIds = allOptions.map((o) => o.ambulance.id).toSet();
    final previewAmbulances = state.ambulances.map((a) {
      if (a.id == option.ambulance.id) {
        return a.copyWith(status: AmbulanceStatus.dispatched);
      }
      if (optionIds.contains(a.id)) {
        return a.copyWith(status: AmbulanceStatus.available);
      }
      return a;
    }).toList();

    final selectedUnit = option.ambulance.copyWith(
      status: AmbulanceStatus.dispatched,
    );
    final markers = await _mergeAmbulanceMarkers(
      state.markers,
      previewAmbulances,
      selectableIds: optionIds,
    );
    if (!ref.mounted) return;

    final passedPolyline = _buildRoutePolyline(
      id: 'route_passed',
      points: option.routeInfo.polylinePoints,
      color: const Color(0xFF9CA3AF),
      zIndex: 0,
    );
    final activePolyline = _buildRoutePolyline(
      id: 'route',
      points: option.routeInfo.polylinePoints,
      color: const Color(0xFFD32F2F),
      zIndex: 1,
    );

    state = state.copyWith(
      ambulances: previewAmbulances,
      routeOptions: allOptions,
      assignedAmbulance: selectedUnit,
      dispatchStatus: DispatchStatus.selecting,
      routeInfo: option.routeInfo,
      polylines: {passedPolyline, activePolyline},
      markers: markers,
      isLoading: false,
      isDriving: false,
    );

    _fitCameraToRoute(option.routeInfo.polylinePoints);
  }

  Future<void> startDrive() async {
    final unit = state.assignedAmbulance;
    final points = state.routeInfo?.polylinePoints;
    if (unit == null || points == null || points.length < 2) return;

    final dispatchedUnit = unit.copyWith(status: AmbulanceStatus.dispatched);
    final icon = await _buildAmbulanceIcon(dispatchedUnit.status);
    if (!ref.mounted) return;

    final activePoints = state.routeInfo?.polylinePoints;
    if (activePoints == null || activePoints.length < 2) return;

    final updatedAmbulances = state.ambulances
        .map((a) => a.id == dispatchedUnit.id ? dispatchedUnit : a)
        .toList();
    final markers = await _mergeAmbulanceMarkers(
      state.markers,
      updatedAmbulances,
    );
    if (!ref.mounted) return;

    state = state.copyWith(
      ambulances: updatedAmbulances,
      assignedAmbulance: dispatchedUnit,
      routeOptions: const [],
      markers: markers,
      isDriving: true,
      dispatchStatus: DispatchStatus.enRoute,
    );
    _animateAmbulanceAlongRoute(dispatchedUnit, activePoints, icon);
  }

  void stopDrive() {
    _animationTimer?.cancel();
    state = state.copyWith(isDriving: false);
  }

  Future<void> cancelDispatch() async {
    _animationTimer?.cancel();
    final resetAmbulances = _initialAmbulances.isNotEmpty
        ? _initialAmbulances
        : state.ambulances
              .map(
                (a) => a.status == AmbulanceStatus.dispatched
                    ? a.copyWith(status: AmbulanceStatus.available)
                    : a,
              )
              .toList();

    final baseMarkers = _markersWithout(const {'destination'});
    final markers = await _mergeAmbulanceMarkers(baseMarkers, resetAmbulances);
    if (!ref.mounted) return;

    state = state.copyWith(
      clearDestination: true,
      clearAssignedAmbulance: true,
      clearRouteInfo: true,
      routeOptions: const [],
      dispatchStatus: DispatchStatus.idle,
      polylines: const {},
      ambulances: resetAmbulances,
      markers: markers,
      isDriving: false,
      remainingDistance: '',
      remainingDuration: '',
    );

    if (state.currentLocation != null) {
      _animateTo(state.currentLocation!);
    }
  }

  List<Ambulance> _seedAmbulances(LatLng origin) {
    // Realistic offsets (~0.6 km to ~2.8 km) around the user's position.
    const specs = [
      ('amb_101', 'Ambulance #101', 'ICU Unit', 0.0065, 0.0055, 35.0, AmbulanceStatus.available),
      ('amb_102', 'Ambulance #102', 'Basic Life Support', -0.0080, 0.0070, 140.0, AmbulanceStatus.available),
      ('amb_103', 'Ambulance #103', 'Rapid Response', 0.0110, -0.0095, 225.0, AmbulanceStatus.available),
      ('amb_104', 'Ambulance #104', 'ICU Unit', -0.0145, -0.0110, 310.0, AmbulanceStatus.available),
      ('amb_105', 'Ambulance #105', 'Basic Life Support', 0.0040, -0.0140, 80.0, AmbulanceStatus.busy),
    ];

    return specs
        .map(
          (s) => Ambulance(
            id: s.$1,
            unitName: s.$2,
            vehicleType: s.$3,
            position: LatLng(origin.latitude + s.$4, origin.longitude + s.$5),
            heading: s.$6,
            status: s.$7,
          ),
        )
        .toList();
  }

  Future<Set<Marker>> _mergeAmbulanceMarkers(
    Set<Marker> existing,
    List<Ambulance> ambulances, {
    Set<String> selectableIds = const {},
  }) async {
    final cleaned = existing
        .where((m) => !m.markerId.value.startsWith('amb_'))
        .toSet();

    for (final unit in ambulances) {
      final icon = await _buildAmbulanceIcon(unit.status);
      cleaned.add(
        _ambulanceMarker(
          unit,
          icon,
          onTap: selectableIds.contains(unit.id)
              ? () => selectAmbulanceOption(unit.id)
              : null,
        ),
      );
    }
    return cleaned;
  }

  Marker _ambulanceMarker(
    Ambulance unit,
    BitmapDescriptor icon, {
    VoidCallback? onTap,
  }) {
    final statusLabel = switch (unit.status) {
      AmbulanceStatus.available => 'Available',
      AmbulanceStatus.busy => 'On another call',
      AmbulanceStatus.dispatched => 'Selected / Dispatched',
    };
    return Marker(
      markerId: MarkerId(unit.id),
      position: unit.position,
      rotation: unit.heading,
      anchor: const Offset(0.5, 0.5),
      flat: true,
      icon: icon,
      zIndexInt: unit.status == AmbulanceStatus.dispatched ? 3 : 2,
      onTap: onTap,
      infoWindow: InfoWindow(
        title: '${unit.unitName} (${unit.vehicleType})',
        snippet: statusLabel,
      ),
    );
  }

  Polyline _buildRoutePolyline({
    required String id,
    required List<LatLng> points,
    required Color color,
    int zIndex = 1,
  }) {
    return Polyline(
      polylineId: PolylineId(id),
      points: points,
      color: color,
      width: 5,
      zIndex: zIndex,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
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

  void _animateAmbulanceAlongRoute(
    Ambulance unit,
    List<LatLng> points,
    BitmapDescriptor ambulanceIcon,
  ) {
    _animationTimer?.cancel();
    if (points.length < 2) return;

    double totalLength = 0;
    for (int i = 0; i < points.length - 1; i++) {
      totalLength += _distanceBetweenPoints(points[i], points[i + 1]);
    }
    if (totalLength <= 0) {
      state = state.copyWith(
        isDriving: false,
        dispatchStatus: DispatchStatus.arrived,
      );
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
    final passedPolyline = _buildRoutePolyline(
      id: 'route_passed',
      points: points,
      color: const Color(0xFF9CA3AF),
      zIndex: 0,
    );

    int elapsed = 0;
    int segIndex = 0;
    int tickCount = 0;
    double currentHeading = _bearing(points.first, points[1]);
    String lastDistance = '';
    String lastDuration = '';

    // Center smoothly on the ambulance once when dispatch starts; avoid rotating camera per tick.
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: points.first, zoom: 15.5),
      ),
    );

    _animationTimer = Timer.periodic(const Duration(milliseconds: _tickMs), (
      timer,
    ) {
      if (!ref.mounted) {
        timer.cancel();
        return;
      }

      elapsed += _tickMs;
      tickCount++;
      if (elapsed >= totalMs) {
        timer.cancel();
        final finalHeading = _bearing(points[points.length - 2], points.last);
        final arrivedUnit = unit.copyWith(
          position: points.last,
          heading: finalHeading,
        );
        final finalMarker = _ambulanceMarker(arrivedUnit, ambulanceIcon);
        state = state.copyWith(
          assignedAmbulance: arrivedUnit,
          ambulances: state.ambulances
              .map((a) => a.id == arrivedUnit.id ? arrivedUnit : a)
              .toList(),
          isDriving: false,
          dispatchStatus: DispatchStatus.arrived,
          remainingDistance: '0 m',
          remainingDuration: 'Arrived',
          polylines: {passedPolyline},
          markers: _markersWith(finalMarker),
        );
        _mapController?.animateCamera(CameraUpdate.newLatLng(points.last));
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

      // Look slightly ahead near segment end so turns rotate smoothly into the next street.
      final lookAhead = (segT > 0.65 && segIndex + 2 < points.length)
          ? points[segIndex + 2]
          : to;
      if ((lookAhead.latitude - pos.latitude).abs() > 1e-6 ||
          (lookAhead.longitude - pos.longitude).abs() > 1e-6) {
        final targetHeading = _bearing(pos, lookAhead);
        currentHeading = _lerpAngle(currentHeading, targetHeading, 0.35);
      }

      final remaining = 1.0 - t;
      final remainingDist = totalDistanceKm * remaining;
      final remainingDur = totalDurationMin * remaining;

      final nextDistance = remainingDist < 1
          ? '${(remainingDist * 1000).toStringAsFixed(0)} m'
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

      Set<Polyline>? updatedPolylines;
      if (tickCount % _polylineUpdateEveryTicks == 0) {
        final remainingPoints = <LatLng>[pos, ...points.sublist(segIndex + 1)];
        updatedPolylines = {
          passedPolyline,
          _buildRoutePolyline(
            id: 'route',
            points: remainingPoints,
            color: const Color(0xFFD32F2F),
            zIndex: 1,
          ),
        };
      }

      final movedUnit = unit.copyWith(position: pos, heading: currentHeading);
      final movingMarker = _ambulanceMarker(movedUnit, ambulanceIcon);
      state = state.copyWith(
        assignedAmbulance: movedUnit,
        markers: _markersWith(movingMarker),
        polylines: updatedPolylines,
        remainingDistance: metricsChanged ? nextDistance : null,
        remainingDuration: metricsChanged ? nextDuration : null,
      );

      if (tickCount % _cameraFollowEveryTicks == 0) {
        _mapController?.animateCamera(CameraUpdate.newLatLng(pos));
      }
    });
  }

  double _lerpAngle(double from, double to, double t) {
    final diff = ((to - from + 540) % 360) - 180;
    return (from + diff * t + 360) % 360;
  }

  double _parseDistance(String? text) {
    if (text == null || text.isEmpty) return 0;
    final value = double.tryParse(text.replaceAll(_nonNumericRegex, '')) ?? 0;
    return text.contains('m') && !text.contains('km') ? value / 1000 : value;
  }

  double _parseDuration(String? text) {
    if (text == null || text.isEmpty) return 0;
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

  /// Renders and caches a top-down ambulance icon styled by [status].
  Future<BitmapDescriptor> _buildAmbulanceIcon(AmbulanceStatus status) async {
    final cached = _ambulanceIconCache[status];
    if (cached != null) return cached;

    final dpr = ui.PlatformDispatcher.instance.views.isNotEmpty
        ? ui.PlatformDispatcher.instance.views.first.devicePixelRatio
        : 2.0;
    const logicalSize = 32.0;
    const baseSize = 96.0;
    final pixelSize = (logicalSize * dpr).round().clamp(48, 128);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(pixelSize / baseSize);

    final isBusy = status == AmbulanceStatus.busy;
    final isDispatched = status == AmbulanceStatus.dispatched;

    final shadowPaint = Paint()
      ..color = Colors.black38
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final tirePaint = Paint()..color = const Color(0xFF1F2937);
    final bodyPaint = Paint()
      ..color = isBusy ? const Color(0xFFE5E7EB) : Colors.white;
    final borderPaint = Paint()
      ..color = isDispatched
          ? const Color(0xFFD32F2F)
          : (isBusy ? const Color(0xFF9CA3AF) : const Color(0xFFDC2626))
      ..style = PaintingStyle.stroke
      ..strokeWidth = isDispatched ? 3.5 : 2.5;
    final glassPaint = Paint()..color = const Color(0xFF1E293B);
    final crossPaint = Paint()
      ..color = isBusy ? const Color(0xFF9CA3AF) : const Color(0xFFD32F2F);
    final lightRedPaint = Paint()
      ..color = isBusy ? const Color(0xFF9CA3AF) : const Color(0xFFEF4444);
    final lightBluePaint = Paint()
      ..color = isBusy ? const Color(0xFF9CA3AF) : const Color(0xFF2563EB);
    final headlightPaint = Paint()..color = const Color(0xFFFFF9C4);

    final layers = [
      (const Rect.fromLTWH(28, 12, 44, 76), 12.0, shadowPaint),
      (const Rect.fromLTWH(22, 22, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(66, 22, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(22, 58, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(66, 58, 8, 16), 3.0, tirePaint),
      (const Rect.fromLTWH(26, 10, 44, 76), 12.0, bodyPaint),
      (const Rect.fromLTWH(26, 10, 44, 76), 12.0, borderPaint),
      // Windshield (front = top)
      (const Rect.fromLTWH(31, 20, 34, 15), 5.0, glassPaint),
      // Emergency lightbar
      (const Rect.fromLTWH(34, 38, 14, 5), 2.0, lightRedPaint),
      (const Rect.fromLTWH(48, 38, 14, 5), 2.0, lightBluePaint),
      // Red cross on roof
      (const Rect.fromLTWH(45, 50, 6, 20), 1.5, crossPaint),
      (const Rect.fromLTWH(38, 57, 20, 6), 1.5, crossPaint),
      // Headlights
      (const Rect.fromLTWH(31, 12, 9, 4), 2.0, headlightPaint),
      (const Rect.fromLTWH(56, 12, 9, 4), 2.0, headlightPaint),
    ];

    for (final (rect, radius, paint) in layers) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        paint,
      );
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(pixelSize, pixelSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    final descriptor = BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      imagePixelRatio: pixelSize / logicalSize,
    );
    _ambulanceIconCache[status] = descriptor;
    return descriptor;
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
