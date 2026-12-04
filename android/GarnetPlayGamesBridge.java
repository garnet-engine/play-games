package org.garnet.playgames;

import android.app.Activity;
import com.google.android.gms.games.PlayGames;
import com.google.android.gms.games.PlayGamesSdk;
import com.google.android.gms.games.SnapshotsClient;
import com.google.android.gms.games.snapshot.Snapshot;
import com.google.android.gms.games.snapshot.SnapshotMetadataChange;
import java.io.IOException;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Android Play Games Services v2 bridge invoked via JNI from native/play_games_jni.c.
 */
public final class GarnetPlayGamesBridge {
    private static volatile boolean authenticated = false;
    private static volatile String playerId = "";
    private static volatile String displayName = "";
    private static volatile String serverAuthCode = "";
    private static final ConcurrentHashMap<String, byte[]> snapshotCache = new ConcurrentHashMap<>();

    private GarnetPlayGamesBridge() {}

    public static void initialize(Activity activity) {
        PlayGamesSdk.initialize(activity);
        PlayGames.getGamesSignInClient(activity).isAuthenticated().addOnCompleteListener(task -> {
            authenticated = task.isSuccessful() && task.getResult().isAuthenticated();
            if (authenticated) {
                fetchPlayer(activity);
            }
        });
    }

    public static void signIn(Activity activity) {
        PlayGames.getGamesSignInClient(activity).signIn().addOnCompleteListener(task -> {
            authenticated = task.isSuccessful() && task.getResult().isAuthenticated();
            if (authenticated) {
                fetchPlayer(activity);
            }
        });
    }

    private static void fetchPlayer(Activity activity) {
        PlayGames.getPlayersClient(activity).getCurrentPlayer().addOnCompleteListener(task -> {
            if (task.isSuccessful() && task.getResult() != null) {
                playerId = task.getResult().getPlayerId();
                displayName = task.getResult().getDisplayName();
            }
        });
    }

    public static boolean isAuthenticated() { return authenticated; }
    public static String getPlayerId() { return playerId; }
    public static String getDisplayName() { return displayName; }

    public static boolean unlockAchievement(Activity activity, String achievementId) {
        if (!authenticated) return false;
        PlayGames.getAchievementsClient(activity).unlock(achievementId);
        return true;
    }

    public static boolean incrementAchievement(Activity activity, String achievementId, int steps) {
        if (!authenticated || steps <= 0) return false;
        PlayGames.getAchievementsClient(activity).increment(achievementId, steps);
        return true;
    }

    public static boolean incrementEvent(Activity activity, String eventId, int amount) {
        if (!authenticated || amount <= 0) return false;
        PlayGames.getEventsClient(activity).increment(eventId, amount);
        return true;
    }

    public static boolean submitScore(Activity activity, String leaderboardId, long score) {
        if (!authenticated) return false;
        PlayGames.getLeaderboardsClient(activity).submitScore(leaderboardId, score);
        return true;
    }

    public static boolean writeSnapshot(Activity activity, String slot, byte[] data, String description) {
        if (!authenticated || slot == null || data == null) return false;
        snapshotCache.put(slot, data);
        SnapshotsClient client = PlayGames.getSnapshotsClient(activity);
        client.open(slot, true, SnapshotsClient.RESOLUTION_POLICY_MOST_RECENTLY_MODIFIED)
            .addOnCompleteListener(task -> {
                if (!task.isSuccessful() || task.getResult().getData() == null) return;
                Snapshot snapshot = task.getResult().getData();
                snapshot.getSnapshotContents().writeBytes(data);
                SnapshotMetadataChange change = new SnapshotMetadataChange.Builder()
                    .setDescription(description != null ? description : slot)
                    .build();
                client.commitAndClose(snapshot, change);
            });
        return true;
    }

    public static byte[] readSnapshot(Activity activity, String slot) {
        byte[] cached = snapshotCache.get(slot);
        if (cached != null) return cached;
        if (!authenticated) return null;
        SnapshotsClient client = PlayGames.getSnapshotsClient(activity);
        client.open(slot, false, SnapshotsClient.RESOLUTION_POLICY_MOST_RECENTLY_MODIFIED)
            .addOnCompleteListener(task -> {
                if (!task.isSuccessful() || task.getResult().getData() == null) return;
                Snapshot snapshot = task.getResult().getData();
                try {
                    byte[] bytes = snapshot.getSnapshotContents().readFully();
                    if (bytes != null) snapshotCache.put(slot, bytes);
                } catch (IOException ignored) {
                } finally {
                    client.discardAndClose(snapshot);
                }
            });
        return snapshotCache.get(slot);
    }

    public static boolean deleteSnapshot(Activity activity, String slot) {
        snapshotCache.remove(slot);
        if (!authenticated) return false;
        SnapshotsClient client = PlayGames.getSnapshotsClient(activity);
        client.open(slot, false, SnapshotsClient.RESOLUTION_POLICY_MOST_RECENTLY_MODIFIED)
            .addOnCompleteListener(task -> {
                if (task.isSuccessful() && task.getResult().getData() != null) {
                    client.delete(task.getResult().getData().getMetadata());
                }
            });
        return true;
    }

    public static String requestServerAuthCode(Activity activity, String serverClientId, boolean forceRefresh) {
        if (!authenticated) return "";
        PlayGames.getGamesSignInClient(activity)
            .requestServerSideAccess(serverClientId, forceRefresh)
            .addOnCompleteListener(task -> {
                if (task.isSuccessful() && task.getResult() != null) {
                    serverAuthCode = task.getResult();
                }
            });
        return serverAuthCode;
    }
}
