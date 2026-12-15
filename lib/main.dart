import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maps_live_tracking_demo/map_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: const MapScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}
