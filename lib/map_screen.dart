import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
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

    final (navigationActive, viewRole) = ref.watch(
      mapProvider.select((s) => (s.navigationActive, s.viewRole)),
    );
    final showDriverUi =
        navigationActive && viewRole == DispatchViewRole.driver;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Column(
        children: [
          navigationActive
              ? const _NavigationRoleBar()
              : const SizedBox.shrink(),
          Expanded(
            child: SafeArea(
              top: false,
              bottom: showDriverUi,
              child: Stack(
                children: [
                  const _MapCanvas(),
                  Positioned(
                    top: 8,
                    left: 16,
                    right: 16,
                    child: SafeArea(
                      top: !navigationActive,
                      bottom: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!navigationActive) const PlaceSearchBar(),
                          const _LoadingBar(),
                        ],
                      ),
                    ),
                  ),
                  if (!showDriverUi)
                    const Positioned(
                      left: 16,
                      right: 16,
                      bottom: 24,
                      child: SafeArea(top: false, child: _BottomControls()),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavigationRoleBar extends ConsumerWidget {
  const _NavigationRoleBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (viewRole, isDriving, dispatchStatus) = ref.watch(
      mapProvider.select((s) => (s.viewRole, s.isDriving, s.dispatchStatus)),
    );
    final notifier = ref.read(mapProvider.notifier);
    final isArrived = dispatchStatus == DispatchStatus.arrived;

    return Material(
      color: const Color(0xFF111827),
      elevation: 2,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      _RoleChip(
                        icon: Icons.person_pin_circle_outlined,
                        label: 'Patient',
                        selected: viewRole == DispatchViewRole.patient,
                        onTap: () =>
                            notifier.setViewRole(DispatchViewRole.patient),
                      ),
                      _RoleChip(
                        icon: Icons.local_shipping_outlined,
                        label: 'Driver',
                        selected: viewRole == DispatchViewRole.driver,
                        onTap: () =>
                            notifier.setViewRole(DispatchViewRole.driver),
                      ),
                    ],
                  ),
                ),
              ),
              if (!isArrived) ...[
                const SizedBox(width: 8),
                IconButton(
                  onPressed:
                      isDriving ? notifier.stopDrive : notifier.startDrive,
                  tooltip: isDriving ? 'Pause' : 'Resume',
                  style: IconButton.styleFrom(
                    backgroundColor: isDriving
                        ? Colors.orange.shade700
                        : const Color(0xFF1A73E8),
                    foregroundColor: Colors.white,
                  ),
                  icon: Icon(
                    isDriving ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: notifier.cancelDispatch,
                  tooltip: 'Cancel dispatch',
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFD32F2F),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _RoleChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? const Color(0xFF111827) : Colors.white70,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? const Color(0xFF111827) : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapCanvas extends ConsumerWidget {
  const _MapCanvas();

  static const _initial = CameraPosition(
    target: LatLng(latitude: 27.23, longitude: 84.45),
    zoom: AppConstants.defaultZoom,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(mapProvider.notifier);

    void onLocationPicked(LatLng latLng, {bool isLongPress = false}) {
      final mapState = ref.read(mapProvider);
      if (mapState.navigationActive) return;
      if (!isLongPress && mapState.dispatchStatus == DispatchStatus.selecting) {
        return;
      }
      FocusScope.of(context).unfocus();
      notifier.selectDestinationAt(latLng);
    }

    void onPoiPicked(PointOfInterest poi) {
      final mapState = ref.read(mapProvider);
      if (mapState.navigationActive ||
          mapState.dispatchStatus == DispatchStatus.selecting) {
        return;
      }
      FocusScope.of(context).unfocus();
      if (poi.placeID.isNotEmpty) {
        notifier.selectDestinationByPlaceId(
          poi.placeID,
          label: poi.name.isNotEmpty ? poi.name : 'Selected place',
        );
      } else {
        notifier.selectDestinationAt(
          poi.latLng,
          label: poi.name.isNotEmpty ? poi.name : 'Selected place',
        );
      }
    }

    return GoogleMapsNavigationView(
      initialCameraPosition: _initial,
      initialNavigationUIEnabledPreference:
          NavigationUIEnabledPreference.disabled,
      onViewCreated: notifier.setController,
      onMapClicked: onLocationPicked,
      onMapLongClicked: (latLng) => onLocationPicked(latLng, isLongPress: true),
      onPoiClicked: onPoiPicked,
      onMarkerClicked: notifier.onMarkerClicked,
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
      navigationActive,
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
          s.navigationActive,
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
          onPressed: notifier.recenterActiveView,
          tooltip: navigationActive ? 'Recenter on route' : 'My location',
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1A73E8),
          child: Icon(
            navigationActive ? Icons.center_focus_strong : Icons.my_location,
          ),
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
