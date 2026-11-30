-- =============================================================
-- GameOn – Fix: guest/participant removal didn't update live UI
--
-- Supabase Realtime filters (e.g. "match_id=eq.X") can only be evaluated
-- on DELETE events if Postgres includes the filtered column in the old
-- row image. With the default REPLICA IDENTITY, DELETE only carries the
-- primary key, so any filtered subscription (like a match detail screen
-- watching its own participants) never received DELETE events at all —
-- only unfiltered subscriptions (the global feed listener) did. This
-- caused the host's own screen to show a stale player count after
-- removing a guest, while the rest of the app was already correct.
-- =============================================================

ALTER TABLE match_participants REPLICA IDENTITY FULL;
