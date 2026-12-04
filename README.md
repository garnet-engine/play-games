# Garnet Play Games

Google Play Games Services v2 platform services provider implementing `Garnet::Services::Backend` for Android.

## Features

- **Android JNI + Java Bridge (`native/play_games_jni.c` + `android/GarnetPlayGamesBridge.java`)**: wraps `PlayGamesSdk`, `GamesSignInClient`, `PlayersClient`, `AchievementsClient`, `LeaderboardsClient`, `SnapshotsClient` (Saved Games), `EventsClient`, and `requestServerSideAccess`.
- **Unified `Garnet::Services::Backend` (`provider_name == "play_games"`)**:
  - Player authentication, player ID & display name.
  - Achievements (instant unlock & incremental step progress).
  - Events mapped to `increment_stat`.
  - Leaderboards (`submit_score`, `fetch_scores`).
  - Saved Games (`cloud_write`, `cloud_read`, `cloud_delete`, `cloud_list`) via `SnapshotsClient`.
- **Play Games-specific APIs**: `request_server_auth_code(server_client_id, force_refresh:)`, `increment_event(event_id, amount)`.
