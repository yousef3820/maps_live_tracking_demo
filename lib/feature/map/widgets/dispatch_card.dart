import 'package:maps_live_tracking_demo/feature/map/model/ambulance.dart';
import 'package:maps_live_tracking_demo/feature/map/services/directions_service.dart';
import 'package:material_ui/material_ui.dart';

/// Bottom emergency card for comparing nearby ambulances and tracking dispatch.
class DispatchCard extends StatelessWidget {
  final int availableCount;
  final bool hasCustomPickup;
  final DispatchStatus dispatchStatus;
  final List<AmbulanceRouteOption> routeOptions;
  final Ambulance? assignedAmbulance;
  final RouteInfo? routeInfo;
  final String remainingDistance;
  final String remainingDuration;
  final bool isDriving;
  final VoidCallback onRequestAmbulance;
  final ValueChanged<String> onSelectOption;
  final VoidCallback onStartDrive;
  final VoidCallback onStopDrive;
  final VoidCallback onCancel;

  const DispatchCard({
    super.key,
    required this.availableCount,
    required this.hasCustomPickup,
    required this.dispatchStatus,
    required this.routeOptions,
    required this.assignedAmbulance,
    required this.routeInfo,
    required this.remainingDistance,
    required this.remainingDuration,
    required this.isDriving,
    required this.onRequestAmbulance,
    required this.onSelectOption,
    required this.onStartDrive,
    required this.onStopDrive,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: switch (dispatchStatus) {
          DispatchStatus.idle => _IdleView(
            availableCount: availableCount,
            hasCustomPickup: hasCustomPickup,
            onRequestAmbulance: onRequestAmbulance,
          ),
          DispatchStatus.searching => const _SearchingView(),
          DispatchStatus.selecting => _SelectingView(
            options: routeOptions,
            selectedId: assignedAmbulance?.id,
            onSelectOption: onSelectOption,
            onStartDrive: onStartDrive,
            onCancel: onCancel,
          ),
          DispatchStatus.dispatched ||
          DispatchStatus.enRoute ||
          DispatchStatus.arrived => _ActiveDispatchView(
            ambulance: assignedAmbulance,
            routeInfo: routeInfo,
            dispatchStatus: dispatchStatus,
            remainingDistance: remainingDistance,
            remainingDuration: remainingDuration,
            isDriving: isDriving,
            onStartDrive: onStartDrive,
            onStopDrive: onStopDrive,
            onCancel: onCancel,
          ),
        },
      ),
    );
  }
}

class _IdleView extends StatelessWidget {
  final int availableCount;
  final bool hasCustomPickup;
  final VoidCallback onRequestAmbulance;

  const _IdleView({
    required this.availableCount,
    required this.hasCustomPickup,
    required this.onRequestAmbulance,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.local_hospital, color: Color(0xFFD32F2F)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                availableCount > 0
                    ? '$availableCount ambulances available nearby'
                    : 'Locating nearby ambulances...',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          hasCustomPickup
              ? 'Pickup: Custom pin (tap map or search to change)'
              : 'Pickup: Your current location (tap map to change)',
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: availableCount > 0 ? onRequestAmbulance : null,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD32F2F),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.emergency_rounded),
            label: const Text(
              'Find Nearest Ambulances',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }
}

class _SearchingView extends StatelessWidget {
  const _SearchingView();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xFFD32F2F),
            ),
          ),
          SizedBox(width: 14),
          Expanded(
            child: Text(
              'Checking live traffic & nearest routes...',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectingView extends StatelessWidget {
  final List<AmbulanceRouteOption> options;
  final String? selectedId;
  final ValueChanged<String> onSelectOption;
  final VoidCallback onStartDrive;
  final VoidCallback onCancel;

  const _SelectingView({
    required this.options,
    required this.selectedId,
    required this.onSelectOption,
    required this.onStartDrive,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.route, color: Color(0xFFD32F2F)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Choose an ambulance (live traffic ETA)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 168),
          child: ListView.separated(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final option = options[index];
              final isSelected = option.ambulance.id == selectedId;
              final isFastest = index == 0;

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelectOption(option.ambulance.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFD32F2F).withValues(alpha: 0.08)
                        : Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFD32F2F)
                          : Colors.grey.shade300,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isSelected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        size: 20,
                        color: isSelected
                            ? const Color(0xFFD32F2F)
                            : Colors.black45,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    option.ambulance.unitName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (isFastest) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(
                                        0xFF2E7D32,
                                      ).withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      'Fastest',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF2E7D32),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              option.ambulance.vehicleType,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            option.routeInfo.duration,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            option.routeInfo.distance,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: selectedId != null ? onStartDrive : null,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD32F2F),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.navigation_rounded),
                label: const Text(
                  'Start Dispatch',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: onCancel,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFD32F2F),
                  side: const BorderSide(color: Color(0xFFD32F2F)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActiveDispatchView extends StatelessWidget {
  final Ambulance? ambulance;
  final RouteInfo? routeInfo;
  final DispatchStatus dispatchStatus;
  final String remainingDistance;
  final String remainingDuration;
  final bool isDriving;
  final VoidCallback onStartDrive;
  final VoidCallback onStopDrive;
  final VoidCallback onCancel;

  const _ActiveDispatchView({
    required this.ambulance,
    required this.routeInfo,
    required this.dispatchStatus,
    required this.remainingDistance,
    required this.remainingDuration,
    required this.isDriving,
    required this.onStartDrive,
    required this.onStopDrive,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final isArrived = dispatchStatus == DispatchStatus.arrived;
    final distance = remainingDistance.isNotEmpty
        ? remainingDistance
        : (routeInfo?.distance ?? '--');
    final duration = remainingDuration.isNotEmpty
        ? remainingDuration
        : (routeInfo?.duration ?? '--');

    final (statusLabel, statusColor) = switch (dispatchStatus) {
      DispatchStatus.dispatched => ('Dispatched', const Color(0xFFE65100)),
      DispatchStatus.enRoute => ('En Route', const Color(0xFF1A73E8)),
      DispatchStatus.arrived => ('Arrived', const Color(0xFF2E7D32)),
      _ => ('Pending', Colors.black54),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.local_hospital, color: Color(0xFFD32F2F)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ambulance?.unitName ?? 'Assigned Ambulance',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (ambulance != null)
                    Text(
                      ambulance!.vehicleType,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _MetricItem(
              icon: Icons.straighten,
              label: 'Distance',
              value: distance,
            ),
            const SizedBox(width: 24),
            _MetricItem(
              icon: Icons.schedule,
              label: 'ETA (Traffic)',
              value: duration,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (isArrived)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onCancel,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.check_circle_outline),
              label: const Text(
                'Done (Reset Demo)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          )
        else
          Row(
            children: [
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: isDriving ? onStopDrive : onStartDrive,
                  style: FilledButton.styleFrom(
                    backgroundColor: isDriving
                        ? Colors.orange.shade700
                        : const Color(0xFF1A73E8),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(
                    isDriving ? Icons.pause_rounded : Icons.navigation_rounded,
                  ),
                  label: Text(
                    isDriving ? 'Pause' : 'Resume',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: onCancel,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD32F2F),
                    side: const BorderSide(color: Color(0xFFD32F2F)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _MetricItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MetricItem({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: Colors.black54),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
            Text(
              value.isNotEmpty ? value : '--',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ],
    );
  }
}
