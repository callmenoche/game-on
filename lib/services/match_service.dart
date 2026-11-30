import 'dart:math';

import '../models/match.dart';
import '../models/match_participant.dart';
import 'supabase_client.dart';

typedef CoPlayer = ({String userId, String username, String? avatarUrl, int count});

class MatchService {
  static final _matches = SupabaseService.table('matches');
  static final _participants = SupabaseService.table('match_participants');

  // ── Feed ──────────────────────────────────────────────────────────────────

  static const int pageSize = 30;

  Future<List<Match>> fetchOpenMatches({SportType? sport, int offset = 0}) async {
    var query = _matches
        .select('*, profiles!matches_creator_id_fkey(username, avatar_url)')
        .eq('status', 'open');

    if (sport != null) {
      query = query.eq('sport_type', sport.name);
    }

    final data = await query
        .order('date_time', ascending: true)
        .range(offset, offset + pageSize - 1);
    return (data as List).map((e) => Match.fromJson(e)).toList();
  }

  /// Matches that already took place, from [since] until now, newest first.
  ///
  /// The feed's own paging walks forward from the oldest open match, so recent
  /// past matches aren't necessarily loaded — this window is fetched on its
  /// own. It keeps `full` matches too (a match that sold out is precisely one
  /// that got played) and drops cancelled ones.
  Future<List<Match>> fetchRecentPastMatches({
    required DateTime since,
    int limit = 200,
  }) async {
    final data = await _matches
        .select('*, profiles!matches_creator_id_fkey(username, avatar_url)')
        .inFilter('status', ['open', 'full'])
        .gte('date_time', since.toUtc().toIso8601String())
        .lt('date_time', DateTime.now().toUtc().toIso8601String())
        .order('date_time', ascending: false)
        .limit(limit);
    return (data as List).map((e) => Match.fromJson(e)).toList();
  }

  // ── Realtime ──────────────────────────────────────────────────────────────

  Stream<Match> watchMatch(String matchId) {
    return SupabaseService.client
        .from('matches')
        .stream(primaryKey: ['id'])
        .eq('id', matchId)
        .map((rows) => Match.fromJson(rows.first));
  }

  Stream<List<MatchParticipant>> watchParticipants(String matchId) {
    return SupabaseService.client
        .from('match_participants')
        .stream(primaryKey: ['id'])
        .eq('match_id', matchId)
        .map((rows) => rows.map(MatchParticipant.fromJson).toList());
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<Match> createMatch(Match match) async {
    final data = await _matches.insert(match.toJson()).select().single();
    return Match.fromJson(data);
  }

  Future<void> joinMatch(String matchId) async {
    final userId = SupabaseService.currentUser!.id;
    await _participants.insert({'match_id': matchId, 'user_id': userId});
  }

  Future<void> joinMatchWithGuests(String matchId, int guestCount) async {
    final userId = SupabaseService.currentUser!.id;
    await _participants.insert({'match_id': matchId, 'user_id': userId});
    if (guestCount > 0) {
      final guests = List.generate(guestCount, (i) => {
        'match_id': matchId,
        'is_guest': true,
        'guest_name': 'Guest ${i + 1}',
        'guest_claim_token': _generateToken(),
        'added_by_user_id': userId,
      });
      await _participants.insert(guests);
    }
  }

  Future<void> addGuestSpots(String matchId, int count) async {
    final userId = SupabaseService.currentUser!.id;
    final guests = List.generate(count, (_) => {
      'match_id': matchId,
      'is_guest': true,
      'guest_name': 'Guest',
      'guest_claim_token': _generateToken(),
      'added_by_user_id': userId,
    });
    await _participants.insert(guests);
  }

  Future<void> claimGuestSpot(String matchId, String token) async {
    final userId = SupabaseService.currentUser!.id;
    final updated = await _participants
        .update({
          'user_id': userId,
          'is_guest': false,
          'guest_claim_token': null,
        })
        .eq('match_id', matchId)
        .eq('guest_claim_token', token)
        .isFilter('user_id', null)
        .select();
    if ((updated as List).isEmpty) {
      throw Exception('Invalid or already claimed');
    }
  }

  Future<void> removeGuestSpot(String participantId) async {
    await _participants.delete().eq('id', participantId);
  }

  Future<void> leaveMatch(String matchId) async {
    final userId = SupabaseService.currentUser!.id;
    await _participants
        .delete()
        .eq('match_id', matchId)
        .eq('user_id', userId);
  }

  Future<bool> isParticipant(String matchId) async {
    final userId = SupabaseService.currentUser!.id;
    final data = await _participants
        .select()
        .eq('match_id', matchId)
        .eq('user_id', userId)
        .maybeSingle();
    return data != null;
  }

  Future<Match> updateMatchDetails(
    String id, {
    String? title,
    String? description,
    DateTime? dateTime,
  }) async {
    final data = await _matches
        .update({
          'title': title,
          'description': description,
          if (dateTime != null) 'date_time': dateTime.toUtc().toIso8601String(),
        })
        .eq('id', id)
        .select()
        .single();
    return Match.fromJson(data);
  }

  Future<void> cancelMatch(String matchId) async {
    await _matches.update({'status': 'cancelled'}).eq('id', matchId);
  }

  Future<void> confirmMatch(String matchId) async {
    await _matches
        .update({'confirmed_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', matchId);
  }

  /// Returns future matches the user will participate in, soonest first.
  Future<List<Match>> fetchUserUpcomingMatches(String userId) async {
    final rows = await SupabaseService.table('match_participants')
        .select('match_id')
        .eq('user_id', userId);
    final ids = (rows as List).map((r) => r['match_id'] as String).toList();
    if (ids.isEmpty) return [];
    final data = await _matches
        .select()
        .inFilter('id', ids)
        .gte('date_time', DateTime.now().toUtc().toIso8601String())
        .order('date_time', ascending: true);
    return (data as List).map((e) => Match.fromJson(e)).toList();
  }

  /// Returns past matches the user participated in, newest first.
  Future<List<Match>> fetchUserMatchHistory(String userId) async {
    final rows = await SupabaseService.table('match_participants')
        .select('match_id')
        .eq('user_id', userId);
    final ids = (rows as List).map((r) => r['match_id'] as String).toList();
    if (ids.isEmpty) return [];
    final data = await _matches
        .select()
        .inFilter('id', ids)
        .lt('date_time', DateTime.now().toUtc().toIso8601String())
        .order('date_time', ascending: false);
    return (data as List).map((e) => Match.fromJson(e)).toList();
  }

  /// Suggested players for [userId]: direct teammates first, and if that
  /// isn't enough to reach [limit], backfilled with teammates-of-teammates
  /// (walked in ranked order, skipping anyone already in the list).
  Future<List<CoPlayer>> fetchSuggestedPlayers(String userId,
      {int limit = 5}) async {
    final direct = await fetchTopCoPlayers(userId, limit: limit);
    if (direct.length >= limit) return direct;

    final seen = {userId, ...direct.map((p) => p.userId)};
    final suggestions = [...direct];

    for (final teammate in direct) {
      if (suggestions.length >= limit) break;
      final secondDegree =
          await fetchTopCoPlayers(teammate.userId, limit: limit);
      for (final candidate in secondDegree) {
        if (suggestions.length >= limit) break;
        if (!seen.add(candidate.userId)) continue;
        suggestions.add(candidate);
      }
    }
    return suggestions;
  }

  /// Players [userId] has shared the most matches with, most-frequent first.
  Future<List<CoPlayer>> fetchTopCoPlayers(String userId,
      {int limit = 8}) async {
    final myRows = await _participants.select('match_id').eq('user_id', userId);
    final matchIds = (myRows as List).map((r) => r['match_id'] as String).toList();
    if (matchIds.isEmpty) return [];

    // NULL user_id (unclaimed guest spots) never match .neq(), so they're
    // excluded automatically — no extra filter needed.
    final rows = await _participants
        .select('user_id')
        .inFilter('match_id', matchIds)
        .neq('user_id', userId);

    final counts = <String, int>{};
    for (final r in rows as List) {
      final uid = r['user_id'] as String?;
      if (uid == null) continue;
      counts[uid] = (counts[uid] ?? 0) + 1;
    }
    if (counts.isEmpty) return [];

    final topIds = (counts.keys.toList()
          ..sort((a, b) => counts[b]!.compareTo(counts[a]!)))
        .take(limit)
        .toList();
    final profiles = await fetchProfiles(topIds);
    return topIds
        .map((id) => (
              userId: id,
              username: profiles[id]?.username ?? 'Player',
              avatarUrl: profiles[id]?.avatarUrl,
              count: counts[id]!,
            ))
        .toList();
  }

  /// Matches of [groupId], filtered by [upcoming] — soonest-first for
  /// upcoming matches, most-recent-first for completed ones.
  Future<List<Match>> fetchGroupMatches(String groupId,
      {required bool upcoming}) async {
    final now = DateTime.now().toUtc().toIso8601String();
    var query = _matches
        .select('*, profiles!matches_creator_id_fkey(username, avatar_url)')
        .eq('group_id', groupId);
    query = upcoming ? query.gte('date_time', now) : query.lt('date_time', now);
    final data =
        await query.order('date_time', ascending: upcoming);
    return (data as List).map((e) => Match.fromJson(e)).toList();
  }

  /// Completed vs upcoming match counts for a group.
  Future<({int completed, int upcoming})> fetchGroupMatchCounts(
      String groupId) async {
    final rows = await _matches.select('date_time').eq('group_id', groupId);
    final now = DateTime.now();
    var completed = 0, upcoming = 0;
    for (final r in rows as List) {
      final dateTime = DateTime.parse(r['date_time'] as String);
      if (dateTime.isBefore(now)) {
        completed++;
      } else {
        upcoming++;
      }
    }
    return (completed: completed, upcoming: upcoming);
  }

  Future<Map<String, ({String username, String? avatarUrl})>> fetchProfiles(List<String> userIds) async {
    if (userIds.isEmpty) return {};
    final data = await SupabaseService.table('profiles')
        .select('id, username, avatar_url')
        .inFilter('id', userIds);
    return {
      for (final r in data as List)
        r['id'] as String: (
          username: r['username'] as String? ?? 'Player',
          avatarUrl: r['avatar_url'] as String?,
        )
    };
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static String _generateToken() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(8, (_) => chars[rand.nextInt(chars.length)]).join();
  }
}
