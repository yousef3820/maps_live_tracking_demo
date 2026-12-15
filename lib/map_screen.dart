import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:maps_live_tracking_demo/core/constants.dart';
import 'package:maps_live_tracking_demo/feature/map/model/ambulance.dart';
import 'package:maps_live_tracking_demo/feature/map/providers/map_provider.dart';
import 'package:maps_live_tracking_demo/feature/map/widgets/dispatch_card.dart';
import 'package:maps_live_tracking_demo/feature/map/widgets/place_search_bar.dart';
import 'package:material_ui/material_ui.dart';

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(mapProvider.notifier).fetchCurrentLocation();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(mapProvider.select((s) => s.error), (prev, next) {
      if (next != null && next != prev) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(next)));
      }
    });

    return const Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          _MapCanvas(),
          Positioned(
            top: 8,
            left: 16,
            right: 16,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [PlaceSearchBar(), _LoadingBar()],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: SafeArea(top: false, child: _BottomControls()),
          ),
        ],
      ),
    );
  }
}

class _MapCanvas extends ConsumerWidget {
  const _MapCanvas();

  static const _initial = CameraPosition(
    target: LatLng(27.23, 84.45),
    zoom: AppConstants.defaultZoom,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (markers, polylines, trafficEnabled) = ref.watch(
      mapProvider.select((s) => (s.markers, s.polylines, s.trafficEnabled)),
    );
    final notifier = ref.read(mapProvider.notifier);

    void onLocationPicked(LatLng latLng) {
      FocusScope.of(context).unfocus();
      notifier.selectDestinationAt(latLng);
    }

    void onPoiPicked(PointOfInterestId poi) {
      FocusScope.of(context).unfocus();
      notifier.selectDestinationByPlaceId(poi.value);
    }

    return GoogleMap(
      mapType: MapType.normal,
      initialCameraPosition: _initial,
      markers: markers,
      polylines: polylines,
      trafficEnabled: trafficEnabled,
      myLocationEnabled: true,
      style: AppConstants.mapStyle,
      myLocationButtonEnabled: false,
      onMapCreated: notifier.setController,
      onTap: onLocationPicked,
      onLongPress: onLocationPicked,
      onPointOfInterestTap: onPoiPicked,
    );
  }
}

class _LoadingBar extends ConsumerWidget {
  const _LoadingBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(mapProvider.select((s) => s.isLoading));
    if (!isLoading) return const SizedBox.shrink();

    return const Padding(
      padding: EdgeInsets.only(top: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.all(Radius.circular(4)),
        child: LinearProgressIndicator(minHeight: 3),
      ),
    );
  }
}

class _BottomControls extends ConsumerWidget {
  const _BottomControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (
      ambulances,
      routeOptions,
      assignedAmbulance,
      dispatchStatus,
      routeInfo,
      remainingDistance,
      remainingDuration,
      isDriving,
      destination,
      trafficEnabled,
    ) = ref.watch(
      mapProvider.select(
        (s) => (
          s.ambulances,
          s.routeOptions,
          s.assignedAmbulance,
          s.dispatchStatus,
          s.routeInfo,
          s.remainingDistance,
          s.remainingDuration,
          s.isDriving,
          s.destination,
          s.trafficEnabled,
        ),
      ),
    );
    final notifier = ref.read(mapProvider.notifier);
    final availableCount = ambulances
        .where((a) => a.status == AmbulanceStatus.available)
        .length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton.small(
          heroTag: 'traffic_toggle',
          onPressed: notifier.toggleTraffic,
          tooltip: trafficEnabled ? 'Hide live traffic' : 'Show live traffic',
          backgroundColor: trafficEnabled
              ? const Color(0xFF1A73E8)
              : Colors.white,
          foregroundColor: trafficEnabled ? Colors.white : Colors.black54,
          child: const Icon(Icons.traffic),
        ),
        const SizedBox(height: 8),
        FloatingActionButton.small(
          heroTag: 'my_location',
          onPressed: notifier.fetchCurrentLocation,
          tooltip: 'My location',
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1A73E8),
          child: const Icon(Icons.my_location),
        ),
        const SizedBox(height: 12),
        DispatchCard(
          availableCount: availableCount,
          hasCustomPickup: destination != null,
          dispatchStatus: dispatchStatus,
          routeOptions: routeOptions,
          assignedAmbulance: assignedAmbulance,
          routeInfo: routeInfo,
          remainingDistance: remainingDistance,
          remainingDuration: remainingDuration,
          isDriving: isDriving,
          onRequestAmbulance: notifier.requestNearestAmbulance,
          onSelectOption: notifier.selectAmbulanceOption,
          onStartDrive: notifier.startDrive,
          onStopDrive: notifier.stopDrive,
          onCancel: notifier.cancelDispatch,
        ),
      ],
    );
  }
}
