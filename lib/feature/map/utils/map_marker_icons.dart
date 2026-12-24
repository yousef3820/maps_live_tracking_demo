import 'dart:ui' as ui;

import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:maps_live_tracking_demo/feature/map/model/ambulance.dart';
import 'package:material_ui/material_ui.dart';

/// Renders and caches custom bitmap [ImageDescriptor]s for map markers.
class MapMarkerIcons {
  final Map<AmbulanceStatus, ImageDescriptor> _ambulanceIconCache = {};
  final Map<(int, String), ImageDescriptor> _markerIconCache = {};

  /// Builds (or returns cached) circular badge icon using the first letter of [label].
  Future<ImageDescriptor?> createCircleMarkerIcon({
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

    final descriptor = await registerBitmapImage(
      bitmap: bytes,
      width: 26,
      height: 26,
    );
    _markerIconCache[cacheKey] = descriptor;
    return descriptor;
  }

  /// Renders and caches a top-down ambulance icon styled by [status].
  Future<ImageDescriptor> getAmbulanceIcon(AmbulanceStatus status) async {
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
      (const Rect.fromLTWH(31, 20, 34, 15), 5.0, glassPaint),
      (const Rect.fromLTWH(34, 38, 14, 5), 2.0, lightRedPaint),
      (const Rect.fromLTWH(48, 38, 14, 5), 2.0, lightBluePaint),
      (const Rect.fromLTWH(45, 50, 6, 20), 1.5, crossPaint),
      (const Rect.fromLTWH(38, 57, 20, 6), 1.5, crossPaint),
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

    final descriptor = await registerBitmapImage(
      bitmap: bytes!,
      imagePixelRatio: pixelSize / logicalSize,
    );
    _ambulanceIconCache[status] = descriptor;
    return descriptor;
  }

  /// Unregisters all cached bitmaps from the native Navigation SDK registry.
  Future<void> clearCache() async {
    _ambulanceIconCache.clear();
    _markerIconCache.clear();
    await clearRegisteredImages().catchError((_) {});
  }
}
