import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:maps_live_tracking_demo/feature/map/model/ambulance.dart';

/// Encapsulates Google Navigation SDK session lifecycle, routing, and simulation.
class NavigationSessionService {
  bool _sessionReady = false;

  bool get isSessionReady => _sessionReady;

  /// Ensures navigation terms are accepted and the native session is initialized.
  Future<bool> ensureInitialized() async {
    if (_sessionReady || await GoogleMapsNavigator.isInitialized()) {
      _sessionReady = true;
      return true;
    }

    final accepted = await GoogleMapsNavigator.areTermsAccepted();
    if (!accepted) {
      final didAccept = await GoogleMapsNavigator.showTermsAndConditionsDialog(
        'Emergency Dispatch Navigation',
        'Maps Live Tracking Demo',
      );
      if (!didAccept) return false;
    }

    await GoogleMapsNavigator.initializeNavigationSession();
    _sessionReady = true;
    return true;
  }

  /// Positions the simulator at [unit] and builds the route to [target],
  /// retrying if the SDK calculated it from real GPS instead of the unit.
  Future<bool> prepareRouteFromAmbulance(
    Ambulance unit,
    LatLng target, {
    required String targetLabel,
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      await GoogleMapsNavigator.simulator.setUserLocation(unit.position);
      await Future<void>.delayed(Duration(milliseconds: 400 + attempt * 400));

      final status = await GoogleMapsNavigator.setDestinations(
        Destinations(
          waypoints: [
            NavigationWaypoint.withLatLngTarget(
              title: targetLabel,
              target: target,
            ),
          ],
          displayOptions: NavigationDisplayOptions(
            showDestinationMarkers: true,
          ),
        ),
      );
      if (status != NavigationRouteStatus.statusOk) {
        debugPrint('setDestinations failed: ${status.name}');
        return false;
      }

      final firstPoint = (await getActiveRoutePoints()).firstOrNull;
      if (firstPoint != null) {
        final offsetMeters = Geolocator.distanceBetween(
          firstPoint.latitude,
          firstPoint.longitude,
          unit.position.latitude,
          unit.position.longitude,
        );
        debugPrint('Route start is ${offsetMeters.round()} m from ambulance');
        if (offsetMeters < 300) return true;
      }

      await GoogleMapsNavigator.clearDestinations();
    }
    return false;
  }

  /// Returns flattened route vertices from the active navigation segments.
  Future<List<LatLng>> getActiveRoutePoints() async {
    final segments = await GoogleMapsNavigator.getRouteSegments();
    return segments
        .expand((s) => s.latLngs ?? const <LatLng?>[])
        .whereType<LatLng>()
        .toList();
  }

  Future<void> startGuidanceAndSimulation() async {
    await GoogleMapsNavigator.startGuidance();
    await GoogleMapsNavigator.simulator.simulateLocationsAlongExistingRoute();
  }

  Future<void> pauseSimulation() async {
    await GoogleMapsNavigator.simulator.pauseSimulation();
  }

  Future<void> resumeSimulation() async {
    await GoogleMapsNavigator.simulator.resumeSimulation();
  }

  Future<void> stopGuidanceOnArrival() async {
    await GoogleMapsNavigator.stopGuidance();
    await GoogleMapsNavigator.simulator.removeUserLocation();
  }

  Future<void> setAudioEnabled(bool enabled) async {
    try {
      await GoogleMapsNavigator.setAudioGuidance(
        NavigationAudioGuidanceSettings(
          guidanceType: enabled
              ? NavigationAudioGuidanceType.alertsAndGuidance
              : NavigationAudioGuidanceType.silent,
        ),
      );
    } catch (e) {
      debugPrint('setAudioGuidance skipped: $e');
    }
  }

  /// Stops guidance/simulation, optionally resets simulated dot to [restoreLocation],
  /// and tears down the Navigation SDK session.
  Future<void> stopAndCleanup({LatLng? restoreLocation}) async {
    if (_sessionReady || await GoogleMapsNavigator.isInitialized()) {
      try {
        await GoogleMapsNavigator.simulator.pauseSimulation();
      } catch (_) {}
      try {
        await GoogleMapsNavigator.stopGuidance();
      } catch (_) {}
      try {
        await GoogleMapsNavigator.clearDestinations();
      } catch (_) {}
      if (restoreLocation != null) {
        try {
          await GoogleMapsNavigator.simulator.setUserLocation(restoreLocation);
        } catch (_) {}
      }
      try {
        await GoogleMapsNavigator.simulator.removeUserLocation();
      } catch (_) {}
      try {
        await GoogleMapsNavigator.cleanup();
      } on SessionNotInitializedException {
        // Already cleaned up.
      } catch (e) {
        debugPrint('Navigation cleanup error: $e');
      }
    }
    _sessionReady = false;
  }

  /// Fire-and-forget cleanup for provider disposal.
  void dispose() {
    if (_sessionReady) {
      unawaited(GoogleMapsNavigator.cleanup().catchError((_) {}));
      _sessionReady = false;
    }
  }
}
