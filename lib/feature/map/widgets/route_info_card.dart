import 'package:maps_live_tracking_demo/feature/map/services/directions_service.dart';
import 'package:material_ui/material_ui.dart';

/// Bottom summary card showing route distance and duration from origin to destination.
class RouteInfoCard extends StatelessWidget {
  final RouteInfo routeInfo;
  final String remainingDistance;
  final String remainingDuration;
  final bool isDriving;
  final VoidCallback onStartDrive;
  final VoidCallback onStopDrive;
  final VoidCallback onClear;

  const RouteInfoCard({
    super.key,
    required this.routeInfo,
    required this.remainingDistance,
    required this.remainingDuration,
    required this.isDriving,
    required this.onStartDrive,
    required this.onStopDrive,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final distance = remainingDistance.isNotEmpty
        ? remainingDistance
        : routeInfo.distance;
    final duration = remainingDuration.isNotEmpty
        ? remainingDuration
        : routeInfo.duration;

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.directions, color: Color(0xFF1A73E8)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Route from your location',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: onClear,
                  tooltip: 'Clear route',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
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
                  label: 'ETA',
                  value: duration,
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isDriving ? onStopDrive : onStartDrive,
                style: FilledButton.styleFrom(
                  backgroundColor: isDriving
                      ? Colors.red.shade600
                      : const Color(0xFF1A73E8),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  isDriving ? Icons.stop_rounded : Icons.navigation_rounded,
                ),
                label: Text(
                  isDriving ? 'Stop' : 'Start Drive',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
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
