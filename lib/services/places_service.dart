import 'supabase_client.dart';

class PlaceSuggestion {
  final String placeId;
  final String mainText;
  final String secondaryText;

  /// Straight-line distance from the autocomplete call's bias point, in
  /// meters. Only present when the call included biasLat/biasLng — the
  /// (New) Places API returns this for free, no extra request needed.
  final int? distanceMeters;

  const PlaceSuggestion({
    required this.placeId,
    required this.mainText,
    required this.secondaryText,
    this.distanceMeters,
  });
}

/// Calls Google's Places/Geocoding APIs through the `places-proxy` Supabase
/// Edge Function rather than directly.
///
/// Google's legacy Places REST API never returns CORS headers, so a direct
/// browser call (Flutter web) is blocked outright regardless of API key
/// configuration; it also rejects HTTP-referrer-restricted keys. Proxying
/// through our own Edge Function sidesteps both — the Google key lives only
/// as a server-side secret, and the function sets its own CORS headers.
class PlacesService {
  static Future<Map<String, dynamic>?> _invoke(
    Map<String, String> queryParameters,
  ) async {
    try {
      final res = await SupabaseService.client.functions.invoke(
        'places-proxy',
        queryParameters: queryParameters,
      );
      if (res.data == null) return null;
      return res.data as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Returns autocomplete suggestions for [input]. When [biasLat]/[biasLng]
  /// are given, nearby results are ranked higher (soft bias, not a hard
  /// restriction — a correct match further away still shows up).
  /// Returns empty list if the request fails.
  static Future<List<PlaceSuggestion>> autocomplete(
    String input,
    String sessionToken, {
    double? biasLat,
    double? biasLng,
  }) async {
    if (input.trim().isEmpty) return [];
    final body = await _invoke({
      'action': 'autocomplete',
      'input': input,
      'sessiontoken': sessionToken,
      if (biasLat != null && biasLng != null) 'lat': '$biasLat',
      if (biasLat != null && biasLng != null) 'lng': '$biasLng',
    });
    if (body == null) return [];
    final suggestions = body['suggestions'] as List<dynamic>? ?? [];
    return suggestions.map((s) {
      final prediction = s['placePrediction'] as Map<String, dynamic>? ?? {};
      final structured =
          prediction['structuredFormat'] as Map<String, dynamic>? ?? {};
      final mainText =
          (structured['mainText'] as Map<String, dynamic>?)?['text'] as String?;
      final secondaryText =
          (structured['secondaryText'] as Map<String, dynamic>?)?['text'] as String?;
      final fullText =
          (prediction['text'] as Map<String, dynamic>?)?['text'] as String?;
      return PlaceSuggestion(
        placeId: prediction['placeId'] as String? ?? '',
        mainText: mainText ?? fullText ?? '',
        secondaryText: secondaryText ?? '',
        distanceMeters: (prediction['distanceMeters'] as num?)?.toInt(),
      );
    }).where((s) => s.placeId.isNotEmpty).toList();
  }

  /// Returns [placeId]'s coordinates only — a minimal field-masked lookup
  /// (cheaper than [getDetails]) used to compute a compass bearing toward
  /// a suggestion before the user has selected it.
  static Future<({double lat, double lng})?> getLocation(
      String placeId) async {
    final body = await _invoke({'action': 'location', 'place_id': placeId});
    if (body == null) return null;
    final loc = body['location'] as Map<String, dynamic>?;
    if (loc == null) return null;
    return (
      lat: (loc['latitude'] as num).toDouble(),
      lng: (loc['longitude'] as num).toDouble(),
    );
  }

  /// Returns place details (name + coordinates) for [placeId].
  /// Returns null on failure.
  static Future<({String name, double lat, double lng})?> getDetails(
    String placeId,
    String sessionToken,
  ) async {
    final body = await _invoke({
      'action': 'details',
      'place_id': placeId,
      'sessiontoken': sessionToken,
    });
    if (body == null) return null;
    final result = body['result'] as Map<String, dynamic>?;
    if (result == null) return null;
    final loc = (result['geometry'] as Map<String, dynamic>?)?['location']
        as Map<String, dynamic>?;
    if (loc == null) return null;
    return (
      name: result['name'] as String? ?? '',
      lat: (loc['lat'] as num).toDouble(),
      lng: (loc['lng'] as num).toDouble(),
    );
  }

  /// Reverse geocodes [lat]/[lng] to a human-readable address string.
  /// Returns null on failure.
  static Future<String?> reverseGeocode(double lat, double lng) async {
    final body = await _invoke({
      'action': 'geocode',
      'latlng': '$lat,$lng',
    });
    if (body == null) return null;
    final results = body['results'] as List<dynamic>? ?? [];
    if (results.isEmpty) return null;
    return (results.first as Map<String, dynamic>)['formatted_address']
        as String?;
  }
}
