import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:maps_live_tracking_demo/feature/map/services/directions_service.dart';

enum AmbulanceStatus { available, busy, dispatched }

enum DispatchStatus { idle, searching, selecting, dispatched, enRoute, arrived }

enum DispatchViewRole { patient, driver }

class Ambulance {
  final String id;
  final String unitName;
  final String vehicleType;
  final LatLng position;
  final double heading;
  final AmbulanceStatus status;

  const Ambulance({
    required this.id,
    required this.unitName,
    required this.vehicleType,
    required this.position,
    this.heading = 0,
    this.status = AmbulanceStatus.available,
  });

  Ambulance copyWith({
    LatLng? position,
    double? heading,
    AmbulanceStatus? status,
  }) => Ambulance(
    id: id,
    unitName: unitName,
    vehicleType: vehicleType,
    position: position ?? this.position,
    heading: heading ?? this.heading,
    status: status ?? this.status,
  );
}

class AmbulanceRouteOption {
  final Ambulance ambulance;
  final RouteInfo routeInfo;
  final double durationMinutes;

  const AmbulanceRouteOption({
    required this.ambulance,
    required this.routeInfo,
    required this.durationMinutes,
  });
}
