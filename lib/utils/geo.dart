import 'dart:math' as math;

/// Initial compass bearing (0-360°, 0 = north) from (lat1,lng1) to
/// (lat2,lng2), for rotating a direction-arrow icon.
double bearingDegrees(
    double lat1, double lng1, double lat2, double lng2) {
  final phi1 = lat1 * math.pi / 180;
  final phi2 = lat2 * math.pi / 180;
  final deltaLambda = (lng2 - lng1) * math.pi / 180;
  final y = math.sin(deltaLambda) * math.cos(phi2);
  final x = math.cos(phi1) * math.sin(phi2) -
      math.sin(phi1) * math.cos(phi2) * math.cos(deltaLambda);
  final theta = math.atan2(y, x);
  return (theta * 180 / math.pi + 360) % 360;
}

/// Formats a distance in meters as "850 m" or "4.6 km".
String formatDistance(int meters) {
  if (meters < 1000) return '$meters m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}
