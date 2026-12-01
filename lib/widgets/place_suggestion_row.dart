import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/places_service.dart';
import '../utils/geo.dart';
import 'game_on_logo.dart';

/// One row in a location-autocomplete suggestion list: pin icon, main/
/// secondary text, and — when the search had a bias point — a distance
/// label with a small compass arrow pointing toward the place.
///
/// The arrow needs the suggestion's actual coordinates, which autocomplete
/// doesn't return (only [PlaceSuggestion.distanceMeters] does, for free).
/// This widget lazily fetches just the coordinates for its own row via
/// [PlacesService.getLocation] once mounted, so the distance text renders
/// immediately and the arrow fades in a moment later.
class PlaceSuggestionRow extends StatefulWidget {
  final PlaceSuggestion suggestion;
  final double? originLat;
  final double? originLng;
  final VoidCallback onTap;

  const PlaceSuggestionRow({
    super.key,
    required this.suggestion,
    required this.originLat,
    required this.originLng,
    required this.onTap,
  });

  @override
  State<PlaceSuggestionRow> createState() => _PlaceSuggestionRowState();
}

class _PlaceSuggestionRowState extends State<PlaceSuggestionRow> {
  double? _bearing;

  @override
  void initState() {
    super.initState();
    _loadBearing();
  }

  Future<void> _loadBearing() async {
    final lat = widget.originLat;
    final lng = widget.originLng;
    if (lat == null || lng == null) return;
    final loc = await PlacesService.getLocation(widget.suggestion.placeId);
    if (loc != null && mounted) {
      setState(() => _bearing = bearingDegrees(lat, lng, loc.lat, loc.lng));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.suggestion;
    final theme = Theme.of(context);
    return InkWell(
      onTap: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.place_outlined,
                size: 18, color: GameOnBrand.saffron.withValues(alpha: 0.7)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.mainText,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (s.secondaryText.isNotEmpty)
                    Text(
                      s.secondaryText,
                      style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurface
                              .withValues(alpha: 0.5)),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (s.distanceMeters != null) ...[
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: _bearing == null
                        ? null
                        : Transform.rotate(
                            angle: _bearing! * math.pi / 180,
                            child: const Icon(Icons.navigation_rounded,
                                size: 14, color: GameOnBrand.saffron),
                          ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatDistance(s.distanceMeters!),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
