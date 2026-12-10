package gg.isme.tv;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import org.json.JSONArray;
import org.json.JSONObject;

/** Durable local viewing state. Every query and write captures a profile ID. */
final class UserLibrary {
    private final CatalogCache helper;
    private final String profile;
    UserLibrary(CatalogCache helper, String profile) {
        this.helper = helper;
        if (profile != null && !profile.matches("local-[a-f0-9]{32}"))
            throw new IllegalArgumentException("Invalid profile");
        this.profile = profile == null ? "legacy" : profile;
    }
    static void createTables(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE IF NOT EXISTS bookmarks (profile_id TEXT NOT NULL, media_id TEXT NOT NULL, media_kind TEXT NOT NULL, tmdb_id INTEGER NOT NULL DEFAULT 0, added_at INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(profile_id,media_id))");
        db.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS bookmarks_tmdb ON bookmarks(profile_id,media_kind,tmdb_id) WHERE tmdb_id>0");
        db.execSQL("CREATE INDEX IF NOT EXISTS bookmarks_added ON bookmarks(profile_id,added_at DESC)");
        db.execSQL("CREATE TABLE IF NOT EXISTS watch_history (profile_id TEXT NOT NULL, media_id TEXT NOT NULL, position_seconds INTEGER NOT NULL, duration_seconds INTEGER NOT NULL, updated_at INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(profile_id,media_id))");
        db.execSQL("CREATE INDEX IF NOT EXISTS watch_history_updated ON watch_history(profile_id,updated_at DESC)");
    }
    private static boolean valid(JSONObject row) {
        return !row.optString("id").isEmpty() && !row.optString("title").isEmpty();
    }
    private void bookmark(SQLiteDatabase db, JSONObject row) {
        if (!valid(row)) throw new IllegalArgumentException("Invalid bookmark");
        String id = row.optString("id");
        if (!id.matches("imdb:tt[0-9]{7,10}|tmdb:(movie|tv):[1-9][0-9]{0,8}"))
            throw new IllegalArgumentException("Invalid bookmark ID");
        String type = row.optString("type");
        String kind = "Series".equals(type) || "Anime".equals(type) ? "tv" : "movie";
        int tmdb = row.optInt("tmdbId", 0);
        if (tmdb <= 0 && id.startsWith("tmdb:")) tmdb = Integer.parseInt(id.substring(id.lastIndexOf(':') + 1));
        ContentValues values = new ContentValues();
        values.put("profile_id", profile);
        values.put("media_id", id);
        values.put("media_kind", kind);
        values.put("tmdb_id", Math.max(0, tmdb));
        values.put("added_at", Math.max(0L, row.optLong("addedAt", 0)));
        values.put("payload", row.toString());
        if (db.insertWithOnConflict("bookmarks", null, values, SQLiteDatabase.CONFLICT_ABORT) == -1)
            throw new IllegalStateException("Bookmark write failed");
    }
    private void history(SQLiteDatabase db, JSONObject row) {
        if (!valid(row) || row.optLong("time", -1) < 0 || row.optLong("duration", -1) < 0)
            throw new IllegalArgumentException("Invalid watch progress");
        ContentValues values = new ContentValues();
        values.put("profile_id", profile);
        values.put("media_id", row.optString("id"));
        values.put("position_seconds", row.optLong("time"));
        values.put("duration_seconds", row.optLong("duration"));
        values.put("updated_at", Math.max(0L, row.optLong("updated", 0)));
        values.put("payload", row.toString());
        if (db.insertWithOnConflict("watch_history", null, values, SQLiteDatabase.CONFLICT_REPLACE) == -1)
            throw new IllegalStateException("History write failed");
    }
    private void trimHistory(SQLiteDatabase db) {
        db.execSQL("DELETE FROM watch_history WHERE profile_id=? AND media_id NOT IN (SELECT media_id FROM watch_history WHERE profile_id=? ORDER BY updated_at DESC,rowid DESC LIMIT 30)", new Object[]{profile,profile});
    }
    String open() throws Exception {
        SQLiteDatabase db = helper.getReadableDatabase();
        return new JSONObject()
            .put("bookmarks", rows(db, "bookmarks", "added_at DESC, rowid ASC"))
            .put("history", rows(db, "watch_history", "updated_at DESC, rowid DESC")).toString();
    }
    private JSONArray rows(SQLiteDatabase db, String table, String order) throws Exception {
        JSONArray result = new JSONArray();
        try (Cursor cursor = db.query(table, new String[]{"payload"}, "profile_id=?", new String[]{profile}, null, null, order)) {
            while (cursor.moveToNext()) result.put(new JSONObject(cursor.getString(0)));
        }
        return result;
    }
    String readBookmarks() throws Exception {
        return rows(helper.getReadableDatabase(), "bookmarks", "added_at DESC, rowid ASC").toString();
    }
    void saveBookmark(String id, String payload) throws Exception {
        SQLiteDatabase db = helper.getWritableDatabase();
        if (payload == null) db.delete("bookmarks", "profile_id=? AND media_id=?", new String[]{profile,id});
        else {
            JSONObject row = new JSONObject(payload);
            if (!id.equals(row.optString("id"))) throw new IllegalArgumentException("Bookmark ID mismatch");
            bookmark(db, row);
        }
    }
    void saveHistory(String id, String payload) throws Exception {
        SQLiteDatabase db = helper.getWritableDatabase();
        db.beginTransaction();
        try {
            if (payload == null) db.delete("watch_history", "profile_id=? AND media_id=?", new String[]{profile,id});
            else {
                JSONObject row = new JSONObject(payload);
                if (!id.equals(row.optString("id"))) throw new IllegalArgumentException("History ID mismatch");
                history(db, row);
                trimHistory(db);
            }
            db.setTransactionSuccessful();
        } finally { db.endTransaction(); }
    }
    void clearHistory() {
        helper.getWritableDatabase().delete("watch_history", "profile_id=?", new String[]{profile});
    }
    void clearProfile() {
        SQLiteDatabase db = helper.getWritableDatabase();
        db.beginTransaction();
        try {
            db.delete("watch_history", "profile_id=?", new String[]{profile});
            db.delete("bookmarks", "profile_id=?", new String[]{profile});
            db.setTransactionSuccessful();
        } finally { db.endTransaction(); }
    }
}
