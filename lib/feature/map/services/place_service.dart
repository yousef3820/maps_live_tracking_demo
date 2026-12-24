import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:maps_live_tracking_demo/feature/map/model/place_result.dart';

class PlacesService {
  static const Duration _requestTimeout = Duration(seconds: 10);

  final String apiKey;
  final http.Client _client;

  PlacesService({required this.apiKey, http.Client? client})
    : _client = client ?? http.Client();

  Future<List<PlaceResult>> getSuggestions(
    String input, {
    String? sessionToken,
    LatLng? locationBias,
    int radiusMeters = 50000,
    String language = 'en',
  }) async {
    if (input.trim().isEmpty) return [];
    if (apiKey.isEmpty) {
      debugPrint('Autocomplete skipped: MAPS_API_KEY is empty.');
      return [];
    }

    final queryParams = <String, String>{
      'input': input,
      'key': apiKey,
      'language': language,
      if (sessionToken != null && sessionToken.isNotEmpty)
        'sessiontoken': sessionToken,
      if (locationBias != null) ...{
        'location': '${locationBias.latitude},${locationBias.longitude}',
        'radius': '$radiusMeters',
      },
    };

    final url = Uri.https(
      'maps.googleapis.com',
      '/maps/api/place/autocomplete/json',
      queryParams,
    );

    final data = await _getOkResponse(url, 'Autocomplete');
    if (data == null) return [];

    final predictions = data['predictions'] as List<dynamic>? ?? [];
    return predictions.map((item) {
      final p = item as Map<String, dynamic>;
      final formatting = p['structured_formatting'] as Map<String, dynamic>?;
      final description = (p['description'] as String?) ?? '';
      return PlaceResult(
        placeId: (p['place_id'] as String?) ?? '',
        description: description,
        primaryText: (formatting?['main_text'] as String?) ?? description,
        secondaryText: (formatting?['secondary_text'] as String?) ?? '',
      );
    }).toList();
  }

  Future<LatLng?> getLatLng(
    String placeId, {
    String? sessionToken,
    String language = 'en',
  }) async {
    if (placeId.trim().isEmpty) return null;
    if (apiKey.isEmpty) {
      debugPrint('Place details skipped: MAPS_API_KEY is empty.');
      return null;
    }

    final queryParams = <String, String>{
      'place_id': placeId,
      'fields': 'geometry',
      'language': language,
      'key': apiKey,
      if (sessionToken != null && sessionToken.isNotEmpty)
        'sessiontoken': sessionToken,
    };

    final url = Uri.https(
      'maps.googleapis.com',
      '/maps/api/place/details/json',
      queryParams,
    );

    final data = await _getOkResponse(url, 'Place details');
    if (data == null) return null;

    final result = data['result'] as Map<String, dynamic>?;
    final geometry = result?['geometry'] as Map<String, dynamic>?;
    final loc = geometry?['location'] as Map<String, dynamic>?;
    final lat = loc?['lat'] as num?;
    final lng = loc?['lng'] as num?;
    if (lat == null || lng == null) return null;

    return LatLng(latitude: lat.toDouble(), longitude: lng.toDouble());
  }

  Future<Map<String, dynamic>?> _getOkResponse(
    Uri url,
    String errorLabel,
  ) async {
    try {
      final response = await _client.get(url).timeout(_requestTimeout);
      if (response.statusCode != 200) {
        debugPrint('$errorLabel HTTP error: ${response.statusCode}');
        return null;
      }
      final data = json.decode(response.body) as Map<String, dynamic>;
      final status = data['status'];
      if (status == 'OK') return data;
      if (status != 'ZERO_RESULTS') {
        final msg = data['error_message'];
        debugPrint(
          '$errorLabel status: $status${msg != null ? ' ($msg)' : ''}',
        );
      }
    } catch (e) {
      debugPrint('$errorLabel error: $e');
    }
    return null;
  }
}
