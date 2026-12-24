import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:maps_live_tracking_demo/core/constants.dart';
import 'package:maps_live_tracking_demo/feature/map/model/ambulance.dart';
import 'package:maps_live_tracking_demo/feature/map/model/place_result.dart';
import 'package:maps_live_tracking_demo/feature/map/services/directions_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/location_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/navigation_session_service.dart';
import 'package:maps_live_tracking_demo/feature/map/services/place_service.dart';
import 'package:maps_live_tracking_demo/feature/map/utils/map_marker_icons.dart';
import 'package:material_ui/material_ui.dart';

class MapState {
  final LatLng? currentLocation;
  final LatLng? destination;
  final List<Ambulance> ambulances;
  final List<AmbulanceRouteOption> routeOptions;
  final Ambulance? assignedAmbulance;
  final DispatchStatus dispatchStatus;
  final RouteInfo? routeInfo;
  final bool trafficEnabled;
  final bool isLoading;
  final bool isDriving;
  final bool navigationActive;
  final DispatchViewRole viewRole;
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
    this.routeInfo,
    this.trafficEnabled = true,
    this.isLoading = false,
    this.isDriving = false,
    this.navigationActive = false,
    this.viewRole = DispatchViewRole.patient,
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
    RouteInfo? routeInfo,
    bool? trafficEnabled,
    bool? isLoading,
    bool? isDriving,
    bool? navigationActive,
    DispatchViewRole? viewRole,
    String? error,
    bool clearError = false,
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
    routeInfo: clearRouteInfo ? null : (routeInfo ?? this.routeInfo),
    trafficEnabled: trafficEnabled ?? this.trafficEnabled,
    isLoading: isLoading ?? this.isLoading,
    isDriving: isDriving ?? this.isDriving,
    navigationActive: navigationActive ?? this.navigationActive,
    viewRole: viewRole ?? this.viewRole,
    error: clearError ? null : (error ?? this.error),
    remainingDistance: remainingDistance ?? this.remainingDistance,
    remainingDuration: remainingDuration ?? this.remainingDuration,
  );
}

class MapNotifier extends Notifier<MapState> {
  static final RegExp _hourRegex = RegExp(r'(\d+)\s*hour');
  static final RegExp _minRegex = RegExp(r'(\d+)\s*min');

  GoogleNavigationViewController? _mapController;
  StreamSubscription<RemainingTimeOrDistanceChangedEvent>? _remainingSub;
  StreamSubscription<OnArrivalEvent>? _arrivalSub;
  StreamSubscription<RoadSnappedLocationUpdatedEvent>? _locationSub;
  List<Ambulance> _initialAmbulances = const [];
  List<LatLng> _activeRoutePoints = const [];
  LatLng? _lastAmbulancePos;
  double _lastAmbulanceHeading = 0;
  DateTime? _dispatchStartedAt;
  double _dispatchStartDistance = 0;
  bool _syncingPatientFrame = false;
  String _pickupLabel = 'Pickup location';

  final MapMarkerIcons _icons = MapMarkerIcons();
  final NavigationSessionService _navService = NavigationSessionService();
  final Map<String, MarkerOptions> _markerOptions = {};
  final Map<String, Marker> _nativeMarkers = {};
  final Map<String, PolylineOptions> _polylineOptions = {};
  final Map<String, String> _nativeMarkerToId = {};

  PlacesService get _placeService => ref.read(placeServiceProvider);
  LocationService get _locationService => ref.read(locationServiceProvider);
  DirectionsService get _directionsService =>
      ref.read(directionsServiceProvider);

  @override
  MapState build() {
    ref.onDispose(_disposeNavigation);
    return const MapState();
  }

  Future<void> setController(GoogleNavigationViewController controller) async {
    _mapController = controller;
    await _enableMyLocationIfPermitted(controller);
    await controller.settings.setMyLocationButtonEnabled(false);
    await controller.settings.setTrafficEnabled(state.trafficEnabled);
    if (AppConstants.mapStyle != null) {
      await controller.setMapStyle(AppConstants.mapStyle);
    }
    if (state.navigationActive) {
      await _applyViewRole(state.viewRole);
      return;
    }
    await controller.setNavigationUIEnabled(false);
    await _syncMarkers();
    await _syncPolylines();
    final initialTarget = state.destination ?? state.currentLocation;
    if (initialTarget != null) {
      _animateTo(initialTarget);
    }
  }

  Future<void> _enableMyLocationIfPermitted(
    GoogleNavigationViewController controller,
  ) async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        await controller.setMyLocationEnabled(true);
      }
    } catch (e) {
      debugPrint('setMyLocationEnabled skipped: $e');
    }
  }

  void _disposeNavigation() {
    _remainingSub?.cancel();
    _arrivalSub?.cancel();
    _locationSub?.cancel();
    _navService.dispose();
    unawaited(_icons.clearCache());
  }

  Future<void> fetchCurrentLocation() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final latLng = await _locationService.getCurrentLocation();
      if (!ref.mounted) return;
      if (latLng == null) {
        state = state.copyWith(isLoading: false, error: 'Location unavailable');
        return;
      }
      if (_mapController != null) {
        await _enableMyLocationIfPermitted(_mapController!);
      }

      final currentMarker = await _buildMarkerOptions(
        position: latLng,
        color: Colors.blue,
        label: 'You',
      );
      if (!ref.mounted) return;

      _markerOptions['current'] = currentMarker;

      var ambulances = state.ambulances;
      if (ambulances.isEmpty) {
        ambulances = _seedAmbulances(latLng);
        _initialAmbulances = ambulances;
        await _setAmbulanceMarkers(ambulances);
        if (!ref.mounted) return;
      } else {
        await _syncMarkers();
      }

      state = state.copyWith(
        currentLocation: latLng,
        ambulances: ambulances,
        isLoading: false,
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

  /// Recenters the Patient map on the active route/unit, or fetches location when idle.
  Future<void> recenterActiveView() async {
    if (!state.navigationActive) {
      await fetchCurrentLocation();
      return;
    }
    if (_activeRoutePoints.isNotEmpty) {
      _fitCameraToRoute(_activeRoutePoints);
      return;
    }
    final target =
        _lastAmbulancePos ?? state.destination ?? state.currentLocation;
    if (target != null) {
      _animateTo(target);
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
    state = state.copyWith(isLoading: true, clearError: true);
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
    _pickupLabel = label;
    await _stopNavigationSession();
    _polylineOptions.clear();
    await _syncPolylines();

    state = state.copyWith(
      isLoading: true,
      isDriving: false,
      navigationActive: false,
      clearError: true,
      routeOptions: const [],
      clearRouteInfo: true,
      clearAssignedAmbulance: true,
      dispatchStatus: DispatchStatus.idle,
      remainingDistance: '',
      remainingDuration: '',
    );

    try {
      final pickupMarker = await _buildMarkerOptions(
        position: latLng,
        color: Colors.red,
        label: label,
      );
      if (!ref.mounted) return;

      _markerOptions['destination'] = pickupMarker;
      final resetAmbulances = _initialAmbulances.isNotEmpty
          ? _initialAmbulances
          : state.ambulances;
      await _setAmbulanceMarkers(resetAmbulances);
      if (!ref.mounted) return;

      state = state.copyWith(
        destination: latLng,
        ambulances: resetAmbulances,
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

  Future<void> toggleTraffic() async {
    final next = !state.trafficEnabled;
    state = state.copyWith(trafficEnabled: next);
    await _mapController?.settings.setTrafficEnabled(next);
  }

  /// Finds the top 3 nearest available ambulances with live traffic ETAs for user selection.
  Future<void> requestNearestAmbulance() async {
    await _stopNavigationSession();

    var pickup = state.destination ?? state.currentLocation;
    if (pickup == null || state.ambulances.isEmpty) {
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
      clearError: true,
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
      candidates.map(
        (unit) => _directionsService.getRoute(unit.position, pickup!),
      ),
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
    await _setAmbulanceMarkers(previewAmbulances);
    if (!ref.mounted) return;

    _polylineOptions
      ..clear()
      ..['route'] = _buildRoutePolyline(
        points: option.routeInfo.polylinePoints,
        color: const Color(0xFFD32F2F),
        zIndex: 1,
      );
    await _syncPolylines();

    state = state.copyWith(
      ambulances: previewAmbulances,
      routeOptions: allOptions,
      assignedAmbulance: selectedUnit,
      dispatchStatus: DispatchStatus.selecting,
      routeInfo: option.routeInfo,
      isLoading: false,
      isDriving: false,
    );

    _fitCameraToRoute(option.routeInfo.polylinePoints);
  }

  Future<void> startDrive() async {
    if (state.navigationActive && !state.isDriving) {
      await _navService.resumeSimulation();
      state = state.copyWith(isDriving: true, clearError: true);
      return;
    }

    final unit = state.assignedAmbulance;
    final target = state.destination ?? state.currentLocation;
    if (unit == null || target == null) return;

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final location =
          state.currentLocation ?? await _locationService.getCurrentLocation();
      if (!ref.mounted) return;
      if (location == null) {
        state = state.copyWith(
          isLoading: false,
          error: 'Location permission is required to start navigation',
        );
        return;
      }

      final ready = await _navService.ensureInitialized();
      if (!ref.mounted) return;
      if (!ready) {
        state = state.copyWith(
          isLoading: false,
          error:
              'Accept navigation terms and grant location permission to start',
        );
        return;
      }

      // Clear preview polyline before initializing the new navigation route.
      _polylineOptions.clear();
      await _syncPolylines();

      final routeReady = await _navService.prepareRouteFromAmbulance(
        unit,
        target,
        targetLabel: _pickupLabel,
      );
      if (!ref.mounted) return;
      if (!routeReady) {
        await _stopNavigationSession();
        state = state.copyWith(
          isLoading: false,
          error: 'Could not start the route from the ambulance. Try again.',
        );
        return;
      }

      final dispatchedUnit = unit.copyWith(status: AmbulanceStatus.dispatched);
      final updatedAmbulances = state.ambulances
          .map((a) => a.id == dispatchedUnit.id ? dispatchedUnit : a)
          .toList();

      final navPoints = await _navService.getActiveRoutePoints();
      _activeRoutePoints = navPoints.isNotEmpty
          ? navPoints
          : (state.routeInfo?.polylinePoints ?? const []);
      _lastAmbulancePos = dispatchedUnit.position;
      _lastAmbulanceHeading = dispatchedUnit.heading;
      _dispatchStartedAt = DateTime.now();
      _dispatchStartDistance = Geolocator.distanceBetween(
        dispatchedUnit.position.latitude,
        dispatchedUnit.position.longitude,
        target.latitude,
        target.longitude,
      );

      state = state.copyWith(
        ambulances: updatedAmbulances,
        assignedAmbulance: dispatchedUnit,
        routeOptions: const [],
        isLoading: false,
        isDriving: true,
        navigationActive: true,
        viewRole: DispatchViewRole.driver,
        dispatchStatus: DispatchStatus.enRoute,
      );

      await _attachNavigationListeners();
      await _navService.startGuidanceAndSimulation();

      if (!ref.mounted) return;
      await _applyViewRole(DispatchViewRole.driver);
    } catch (e) {
      debugPrint('startDrive error: $e');
      await _stopNavigationSession();
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        isDriving: false,
        navigationActive: false,
        error: 'Navigation failed: $e',
      );
    }
  }

  Future<void> stopDrive() async {
    if (state.navigationActive) {
      await _navService.pauseSimulation();
    }
    state = state.copyWith(isDriving: false);
  }

  Future<void> cancelDispatch() async {
    await _stopNavigationSession();
    final resetAmbulances = _initialAmbulances.isNotEmpty
        ? _initialAmbulances
        : state.ambulances
              .map(
                (a) => a.status == AmbulanceStatus.dispatched
                    ? a.copyWith(status: AmbulanceStatus.available)
                    : a,
              )
              .toList();

    _markerOptions.remove('destination');
    _polylineOptions.clear();
    await _syncPolylines();
    await _setAmbulanceMarkers(resetAmbulances);
    if (!ref.mounted) return;

    state = state.copyWith(
      clearError: true,
      clearDestination: true,
      clearAssignedAmbulance: true,
      clearRouteInfo: true,
      routeOptions: const [],
      dispatchStatus: DispatchStatus.idle,
      ambulances: resetAmbulances,
      isDriving: false,
      navigationActive: false,
      viewRole: DispatchViewRole.patient,
      remainingDistance: '',
      remainingDuration: '',
    );

    if (state.currentLocation != null) {
      _animateTo(state.currentLocation!);
    }
    if (_mapController != null) {
      await _enableMyLocationIfPermitted(_mapController!);
    }
  }

  Future<void> setViewRole(DispatchViewRole role) async {
    if (state.viewRole == role) return;
    state = state.copyWith(viewRole: role);
    if (!state.navigationActive) return;
    await _applyViewRole(role);
  }

  Future<void> _applyViewRole(DispatchViewRole role) async {
    final unit = state.assignedAmbulance;
    if (role == DispatchViewRole.driver) {
      _polylineOptions.clear();
      await _syncPolylines();
      await _setAmbulanceMarkers(
        state.ambulances,
        hiddenIds: {if (unit != null) unit.id},
      );
      if (_mapController != null) {
        await _enableMyLocationIfPermitted(_mapController!);
      }
      await _mapController?.setNavigationUIEnabled(true);
      await _mapController?.setNavigationHeaderEnabled(true);
      await _mapController?.setNavigationFooterEnabled(true);
      await _navService.setAudioEnabled(true);
      await _mapController?.followMyLocation(CameraPerspective.tilted);
      return;
    }

    await _mapController?.setMyLocationEnabled(false);
    await _mapController?.setNavigationUIEnabled(false);
    await _navService.setAudioEnabled(false);
    await _setAmbulanceMarkers(state.ambulances);
    if (unit != null) {
      await _updatePatientVisuals(
        _lastAmbulancePos ?? unit.position,
        _lastAmbulanceHeading,
      );
    }
    if (_activeRoutePoints.isNotEmpty) {
      _fitCameraToRoute(_activeRoutePoints);
    }
  }

  void onMarkerClicked(String markerId) {
    final logicalId = _nativeMarkerToId[markerId];
    if (logicalId == null) return;
    if (state.dispatchStatus == DispatchStatus.selecting &&
        state.routeOptions.any((o) => o.ambulance.id == logicalId)) {
      selectAmbulanceOption(logicalId);
    }
  }

  Future<void> _attachNavigationListeners() async {
    await _remainingSub?.cancel();
    await _arrivalSub?.cancel();
    await _locationSub?.cancel();

    _remainingSub =
        GoogleMapsNavigator.setOnRemainingTimeOrDistanceChangedListener(
          (event) {
            if (!ref.mounted) return;
            state = state.copyWith(
              remainingDistance: _formatMeters(event.remainingDistance),
              remainingDuration: _formatSeconds(event.remainingTime),
            );
          },
          remainingTimeThresholdSeconds: 5,
          remainingDistanceThresholdMeters: 25,
        );

    _locationSub =
        await GoogleMapsNavigator.setRoadSnappedLocationUpdatedListener((
          event,
        ) {
          if (!ref.mounted || !state.navigationActive || !state.isDriving) {
            return;
          }
          final nextPos = event.location;
          final prevPos = _lastAmbulancePos;
          if (prevPos != null) {
            final jumpMeters = Geolocator.distanceBetween(
              prevPos.latitude,
              prevPos.longitude,
              nextPos.latitude,
              nextPos.longitude,
            );
            // A simulated ambulance never legitimately jumps 300 m between updates,
            // so this is a real GPS fix leaking in. Ignore it.
            if (jumpMeters > 300) {
              debugPrint(
                'Ignored non-simulated location jump: ${jumpMeters.round()} m',
              );
              return;
            }
            if ((nextPos.latitude - prevPos.latitude).abs() > 1e-5 ||
                (nextPos.longitude - prevPos.longitude).abs() > 1e-5) {
              _lastAmbulanceHeading = _bearing(prevPos, nextPos);
            }
          }
          _lastAmbulancePos = nextPos;

          final unit = state.assignedAmbulance;
          if (unit != null) {
            final movedUnit = unit.copyWith(
              position: nextPos,
              heading: _lastAmbulanceHeading,
            );
            final updatedAmbulances = state.ambulances
                .map((a) => a.id == movedUnit.id ? movedUnit : a)
                .toList();
            state = state.copyWith(
              assignedAmbulance: movedUnit,
              ambulances: updatedAmbulances,
            );
          }

          if (state.viewRole == DispatchViewRole.patient &&
              !_syncingPatientFrame) {
            unawaited(_updatePatientVisuals(nextPos, _lastAmbulanceHeading));
          }
        });

    _arrivalSub = GoogleMapsNavigator.setOnArrivalListener((event) async {
      if (!ref.mounted || !state.navigationActive || !state.isDriving) return;
      final withinStartupWindow =
          _dispatchStartedAt != null &&
          DateTime.now().difference(_dispatchStartedAt!).inSeconds < 2;
      if (withinStartupWindow && _dispatchStartDistance > 250) return;

      final target = state.destination ?? state.currentLocation;
      if (target != null && _lastAmbulancePos != null) {
        final distToTarget = Geolocator.distanceBetween(
          _lastAmbulancePos!.latitude,
          _lastAmbulancePos!.longitude,
          target.latitude,
          target.longitude,
        );
        if (distToTarget > 200) return;
      }

      await _navService.stopGuidanceOnArrival();
      await _mapController?.setNavigationUIEnabled(false);
      if (!ref.mounted) return;

      final finalPos = _lastAmbulancePos ?? state.destination;
      state = state.copyWith(
        isDriving: false,
        viewRole: DispatchViewRole.patient,
        dispatchStatus: DispatchStatus.arrived,
        remainingDistance: '0 m',
        remainingDuration: 'Arrived',
      );
      if (finalPos != null) {
        await _setAmbulanceMarkers(state.ambulances);
        await _updatePatientVisuals(finalPos, _lastAmbulanceHeading);
      }
    });
  }

  /// Updates the dispatched ambulance marker in place without clearing all map markers.
  Future<void> _updatePatientVisuals(LatLng pos, double heading) async {
    final unit = state.assignedAmbulance;
    final controller = _mapController;
    if (unit == null || controller == null) return;

    _syncingPatientFrame = true;
    try {
      final movedUnit = unit.copyWith(position: pos, heading: heading);
      final icon = await _icons.getAmbulanceIcon(movedUnit.status);
      final options = _ambulanceMarkerOptions(movedUnit, icon);
      _markerOptions[movedUnit.id] = options;

      final existingNative = _nativeMarkers[movedUnit.id];
      if (existingNative != null) {
        final updated = await controller.updateMarkers([
          existingNative.copyWith(options: options),
        ]);
        final native = updated.firstOrNull;
        if (native != null) {
          _nativeMarkers[movedUnit.id] = native;
          _nativeMarkerToId[native.markerId] = movedUnit.id;
        }
      } else {
        await _syncMarkers();
      }

      // NavigationView renders its own route line during active guidance; keep custom polylines clear.
      if (_polylineOptions.isNotEmpty) {
        _polylineOptions.clear();
        await _syncPolylines();
      }
    } finally {
      _syncingPatientFrame = false;
    }
  }

  double _bearing(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final dLng = (to.longitude - from.longitude) * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  Future<void> _stopNavigationSession() async {
    await _remainingSub?.cancel();
    await _arrivalSub?.cancel();
    await _locationSub?.cancel();
    _remainingSub = null;
    _arrivalSub = null;
    _locationSub = null;
    _activeRoutePoints = const [];
    _lastAmbulancePos = null;
    _dispatchStartedAt = null;
    _dispatchStartDistance = 0;
    try {
      await _mapController?.setNavigationUIEnabled(false);
    } catch (_) {}
    await _navService.stopAndCleanup(restoreLocation: state.currentLocation);
  }

  String _formatMeters(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatSeconds(double seconds) {
    final minutes = (seconds / 60).ceil();
    if (minutes < 1) return '< 1 min';
    if (minutes < 60) return '$minutes min';
    return '${(minutes / 60).toStringAsFixed(1)} hr';
  }

  List<Ambulance> _seedAmbulances(LatLng origin) {
    // Realistic offsets (~0.6 km to ~2.8 km) around the user's position.
    const specs = [
      (
        'amb_101',
        'Ambulance #101',
        'ICU Unit',
        0.0065,
        0.0055,
        35.0,
        AmbulanceStatus.available,
      ),
      (
        'amb_102',
        'Ambulance #102',
        'Basic Life Support',
        -0.0080,
        0.0070,
        140.0,
        AmbulanceStatus.available,
      ),
      (
        'amb_103',
        'Ambulance #103',
        'Rapid Response',
        0.0110,
        -0.0095,
        225.0,
        AmbulanceStatus.available,
      ),
      (
        'amb_104',
        'Ambulance #104',
        'ICU Unit',
        -0.0145,
        -0.0110,
        310.0,
        AmbulanceStatus.available,
      ),
      (
        'amb_105',
        'Ambulance #105',
        'Basic Life Support',
        0.0040,
        -0.0140,
        80.0,
        AmbulanceStatus.busy,
      ),
    ];

    return specs
        .map(
          (s) => Ambulance(
            id: s.$1,
            unitName: s.$2,
            vehicleType: s.$3,
            position: LatLng(
              latitude: origin.latitude + s.$4,
              longitude: origin.longitude + s.$5,
            ),
            heading: s.$6,
            status: s.$7,
          ),
        )
        .toList();
  }

  Future<void> _setAmbulanceMarkers(
    List<Ambulance> ambulances, {
    Set<String> hiddenIds = const {},
  }) async {
    _markerOptions.removeWhere((id, _) => id.startsWith('amb_'));
    for (final unit in ambulances) {
      if (hiddenIds.contains(unit.id)) continue;
      final icon = await _icons.getAmbulanceIcon(unit.status);
      _markerOptions[unit.id] = _ambulanceMarkerOptions(unit, icon);
    }
    await _syncMarkers();
  }

  Future<void> _syncMarkers() async {
    final controller = _mapController;
    if (controller == null) return;
    await controller.clearMarkers();
    _nativeMarkers.clear();
    _nativeMarkerToId.clear();
    if (_markerOptions.isEmpty) return;

    final entries = _markerOptions.entries.toList();
    final added = await controller.addMarkers(
      entries.map((e) => e.value).toList(),
    );
    for (int i = 0; i < added.length && i < entries.length; i++) {
      final native = added[i];
      if (native != null) {
        final logicalId = entries[i].key;
        _nativeMarkers[logicalId] = native;
        _nativeMarkerToId[native.markerId] = logicalId;
      }
    }
  }

  Future<void> _syncPolylines() async {
    final controller = _mapController;
    if (controller == null) return;
    await controller.clearPolylines();
    if (_polylineOptions.isEmpty) return;
    await controller.addPolylines(_polylineOptions.values.toList());
  }

  MarkerOptions _ambulanceMarkerOptions(Ambulance unit, ImageDescriptor icon) {
    final statusLabel = switch (unit.status) {
      AmbulanceStatus.available => 'Available',
      AmbulanceStatus.busy => 'On another call',
      AmbulanceStatus.dispatched => 'Selected / Dispatched',
    };
    return MarkerOptions(
      position: unit.position,
      rotation: unit.heading,
      anchor: const MarkerAnchor(u: 0.5, v: 0.5),
      flat: true,
      icon: icon,
      zIndex: unit.status == AmbulanceStatus.dispatched ? 3.0 : 2.0,
      infoWindow: InfoWindow(
        title: '${unit.unitName} (${unit.vehicleType})',
        snippet: statusLabel,
      ),
    );
  }

  PolylineOptions _buildRoutePolyline({
    required List<LatLng> points,
    required Color color,
    double zIndex = 1.0,
  }) {
    return PolylineOptions(
      points: points,
      strokeColor: color,
      strokeWidth: 5.0,
      zIndex: zIndex,
      strokeJointType: StrokeJointType.round,
    );
  }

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
          southwest: LatLng(latitude: minLat, longitude: minLng),
          northeast: LatLng(latitude: maxLat, longitude: maxLng),
        ),
        padding: AppConstants.routeZoomPadding,
      ),
    );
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

  void _animateTo(LatLng target) {
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: target, zoom: AppConstants.defaultZoom),
      ),
    );
  }

  Future<MarkerOptions> _buildMarkerOptions({
    required LatLng position,
    required Color color,
    required String label,
  }) async {
    ImageDescriptor? icon;
    try {
      icon = await _icons.createCircleMarkerIcon(color: color, label: label);
    } catch (e) {
      debugPrint('createCircleMarkerIcon error: $e');
    }
    return MarkerOptions(
      position: position,
      anchor: const MarkerAnchor(u: 0.5, v: 0.5),
      icon: icon ?? ImageDescriptor.defaultImage,
      infoWindow: InfoWindow(title: label),
    );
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
