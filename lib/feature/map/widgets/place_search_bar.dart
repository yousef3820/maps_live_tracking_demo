import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:maps_live_tracking_demo/feature/map/model/place_result.dart';
import 'package:maps_live_tracking_demo/feature/map/providers/map_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Floating top search bar with debounced Google Places autocomplete suggestions.
class PlaceSearchBar extends ConsumerStatefulWidget {
  const PlaceSearchBar({super.key});

  @override
  ConsumerState<PlaceSearchBar> createState() => _PlaceSearchBarState();
}

class _PlaceSearchBarState extends ConsumerState<PlaceSearchBar> {
  static final Random _random = Random.secure();

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  List<PlaceResult> _suggestions = const [];
  bool _isSearching = false;
  int _requestToken = 0;
  String? _sessionToken;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _ensureSessionToken() {
    return _sessionToken ??= List.generate(
      16,
      (_) => _random.nextInt(16).toRadixString(16),
    ).join();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _requestToken++;
      _sessionToken = null;
      setState(() {
        _suggestions = const [];
        _isSearching = false;
      });
      return;
    }

    setState(() => _isSearching = true);
    final requestId = ++_requestToken;
    final sessionToken = _ensureSessionToken();
    final locationBias = ref.read(mapProvider).currentLocation;

    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final results = await ref
          .read(placeServiceProvider)
          .getSuggestions(
            trimmed,
            sessionToken: sessionToken,
            locationBias: locationBias,
          );
      if (!mounted || requestId != _requestToken) return;
      setState(() {
        _suggestions = results;
        _isSearching = false;
      });
    });
  }

  void _onSelectPlace(PlaceResult place) {
    _debounce?.cancel();
    _requestToken++;
    final sessionToken = _sessionToken;
    _sessionToken = null;
    _controller.text = place.primaryText;
    _focusNode.unfocus();
    setState(() {
      _suggestions = const [];
      _isSearching = false;
    });
    ref
        .read(mapProvider.notifier)
        .selectDestination(place, sessionToken: sessionToken);
  }

  void _clearSearch() {
    _debounce?.cancel();
    _requestToken++;
    _sessionToken = null;
    _controller.clear();
    _focusNode.unfocus();
    setState(() {
      _suggestions = const [];
      _isSearching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<LatLng?>(mapProvider.select((s) => s.destination), (prev, next) {
      if (prev != null && next == null && _controller.text.isNotEmpty) {
        _clearSearch();
      }
    });

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          color: Colors.white,
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            onChanged: _onQueryChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search pickup location...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _isSearching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (context, value, _) {
                        if (value.text.isEmpty) return const SizedBox.shrink();
                        return IconButton(
                          onPressed: _clearSearch,
                          icon: const Icon(Icons.close),
                        );
                      },
                    ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
          ),
        ),
        if (_suggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView.separated(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: _suggestions.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final place = _suggestions[index];
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.location_on_outlined,
                      color: Color(0xFF1A73E8),
                    ),
                    title: Text(
                      place.primaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: place.secondaryText.isNotEmpty
                        ? Text(
                            place.secondaryText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    onTap: () => _onSelectPlace(place),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}
