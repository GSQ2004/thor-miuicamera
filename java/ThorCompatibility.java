import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.util.Base64;
import android.system.Os;
import android.system.OsConstants;
import android.system.StructStat;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.concurrent.TimeUnit;

/** Root-only maintenance helper. Never clears app data or an entire icon database. */
public final class ThorCompatibility {
    private static void require(boolean ok, String message) {
        if (!ok) throw new IllegalStateException(message);
    }
    private static String command(String... args) throws Exception {
        File output = File.createTempFile("cli-", ".txt", new File(System.getProperty("thor.state")));
        try {
            Process process = new ProcessBuilder(args).redirectErrorStream(true).redirectOutput(output).start();
            if (!process.waitFor(15, TimeUnit.SECONDS)) { process.destroyForcibly(); throw new IOException("E_PROFILE_CLI_TIMEOUT"); }
            require(output.length() < 65536, "E_PROFILE_CLI_OUTPUT");
            String text = new String(Files.readAllBytes(output.toPath()), StandardCharsets.UTF_8);
            require(process.exitValue() == 0, "E_PROFILE_CLI_ACCESS: CLI refused request (exit " + process.exitValue() + ")");
            return text;
        } finally { output.delete(); }
    }
    private static void save(File path, String text) throws Exception {
        require(!path.exists(), "E_BACKUP_EXISTS");
        require(path.createNewFile(), "E_BACKUP_CREATE");
        require(path.setReadable(false, false) && path.setWritable(false, false) &&
                path.setReadable(true, true) && path.setWritable(true, true), "E_BACKUP_MODE");
        try (FileOutputStream stream = new FileOutputStream(path)) {
            stream.write(text.getBytes(StandardCharsets.UTF_8)); stream.getFD().sync();
        }
    }
    private static JSONObject getProfile(String cli, String pkg, String uid) throws Exception {
        JSONObject json = new JSONObject(command(cli, "profile", "get", pkg, "--uid", uid));
        require(pkg.equals(json.getString("key")) && json.getInt("uid") == Integer.parseInt(uid), "E_PROFILE_IDENTITY");
        require(!json.getBoolean("allow_su") && !json.has("root"), "E_APP_ROOT: profile grants root or has unknown schema");
        JSONObject nr = json.getJSONObject("non_root");
        nr.getBoolean("use_default"); nr.getBoolean("umount_modules");
        return json;
    }
    private static void profile(String cli, String pkg, String uid, File directory) throws Exception {
        JSONObject before = getProfile(cli, pkg, uid);
        JSONObject nr = before.getJSONObject("non_root");
        if (!nr.getBoolean("use_default") && !nr.getBoolean("umount_modules")) {
            System.out.println("profile_cli=already-correct"); return;
        }
        File backup = new File(directory, pkg + "-" + uid + ".json");
        save(backup, before.toString(2));
        JSONObject after = new JSONObject(before.toString());
        after.getJSONObject("non_root").put("use_default", false).put("umount_modules", false);
        File pending = new File(directory, pkg + "-" + uid + ".pending.json");
        save(pending, after.toString());
        try {
            command(cli, "profile", "set", pending.getAbsolutePath());
            JSONObject read = getProfile(cli, pkg, uid).getJSONObject("non_root");
            require(!read.getBoolean("use_default") && !read.getBoolean("umount_modules"), "E_PROFILE_CLI_READBACK");
            System.out.println("profile_cli=updated");
        } catch (Exception e) {
            try {
                command(cli, "profile", "set", backup.getAbsolutePath());
                JSONObject restored = getProfile(cli, pkg, uid).getJSONObject("non_root");
                require(restored.getBoolean("use_default") == nr.getBoolean("use_default") &&
                        restored.getBoolean("umount_modules") == nr.getBoolean("umount_modules"), "E_PROFILE_CLI_ROLLBACK_READBACK");
            }
            catch (Exception restore) { throw new IOException("E_PROFILE_CLI_ROLLBACK: original restore refused", e); }
            throw e;
        } finally { pending.delete(); }
    }
    private static void restore(String cli, String pkg, String uid, File directory) throws Exception {
        File backup = new File(directory, pkg + "-" + uid + ".json");
        JSONObject original = new JSONObject(new String(Files.readAllBytes(backup.toPath()), StandardCharsets.UTF_8));
        require(pkg.equals(original.getString("key")) && original.getInt("uid") == Integer.parseInt(uid) &&
                !original.getBoolean("allow_su"), "E_PROFILE_RESTORE_IDENTITY");
        command(cli, "profile", "set", backup.getPath());
        JSONObject read = getProfile(cli, pkg, uid).getJSONObject("non_root");
        JSONObject expected = original.getJSONObject("non_root");
        require(read.getBoolean("use_default") == expected.getBoolean("use_default") &&
                read.getBoolean("umount_modules") == expected.getBoolean("umount_modules"), "E_PROFILE_RESTORE_READBACK");
    }
    private static void icons(String pkg, String user, String serial, File directory) throws Exception {
        require(user.matches("[0-9]+") && serial.matches("[0-9]+"), "E_ICON_USER");
        File path = new File("/data/user/" + user + "/" + pkg + "/databases/app_icons.db");
        if (!path.isFile()) { System.out.println("icon_cache=not-present"); return; }
        File userRoot = new File("/data/user/" + user).getCanonicalFile();
        require(path.getCanonicalFile().equals(new File(userRoot, pkg + "/databases/app_icons.db")), "E_ICON_PATH");
        refreshIcons(path, serial, directory);
    }
    static void refreshIcons(File path, String serial, File directory) throws Exception {
        String[] suffixes = {"", "-wal", "-shm", "-journal"};
        StructStat[] metadata = new StructStat[suffixes.length];
        byte[][] labels = new byte[suffixes.length][];
        for (int i = 0; i < suffixes.length; i++) {
            String file = path.getPath() + suffixes[i];
            if (new File(file).exists()) {
                metadata[i] = Os.lstat(file);
                require(OsConstants.S_ISREG(metadata[i].st_mode), "E_ICON_FILE_TYPE");
                labels[i] = Os.getxattr(file, "security.selinux");
            }
        }
        require(metadata[0] != null, "E_ICON_FILE");
        SQLiteDatabase db = null;
        try {
            db = SQLiteDatabase.openDatabase(path.getAbsolutePath(), null,
                    SQLiteDatabase.OPEN_READWRITE | SQLiteDatabase.NO_LOCALIZED_COLLATORS);
            db.beginTransaction();
            try {
                require(db.isDatabaseIntegrityOk(), "E_ICON_INTEGRITY");
                JSONArray rows = new JSONArray();
                String where = "componentName LIKE ? AND profileId=?";
                String[] values = {"com.android.camera/%", serial};
                try (Cursor cursor = db.query("icons", null, where, values, null, null, null)) {
                    require(cursor.getColumnIndex("componentName") >= 0 && cursor.getColumnIndex("profileId") >= 0,
                            "E_ICON_SCHEMA");
                    require(cursor.getCount() <= 16, "E_ICON_ROW_COUNT");
                    while (cursor.moveToNext()) {
                        JSONObject row = new JSONObject();
                        for (int i = 0; i < cursor.getColumnCount(); i++) {
                            JSONObject cell = new JSONObject().put("type", cursor.getType(i));
                            switch (cursor.getType(i)) {
                                case Cursor.FIELD_TYPE_NULL: cell.put("value", JSONObject.NULL); break;
                                case Cursor.FIELD_TYPE_INTEGER: cell.put("value", cursor.getLong(i)); break;
                                case Cursor.FIELD_TYPE_FLOAT: cell.put("value", cursor.getDouble(i)); break;
                                case Cursor.FIELD_TYPE_BLOB: cell.put("value", Base64.encodeToString(cursor.getBlob(i), Base64.NO_WRAP)); break;
                                default: cell.put("value", cursor.getString(i));
                            }
                            row.put(cursor.getColumnName(i), cell);
                        }
                        rows.put(row);
                    }
                }
                if (rows.length() > 0) {
                    save(new File(directory, "camera-icon-rows.json"), rows.toString());
                    require(db.delete("icons", where, values) == rows.length(), "E_ICON_DELETE_COUNT");
                }
                db.setTransactionSuccessful();
                System.out.println("icon_rows_refreshed=" + rows.length());
            } finally { db.endTransaction(); }
        } finally {
            if (db != null) db.close();
            // SQLite can create journal/WAL files as root. Restore the app's ownership,
            // modes and exact SELinux label before the launcher reopens its cache.
            for (int i = 0; i < suffixes.length; i++) {
                String file = path.getPath() + suffixes[i];
                if (!new File(file).exists()) continue;
                require(OsConstants.S_ISREG(Os.lstat(file).st_mode), "E_ICON_FILE_TYPE");
                StructStat original = metadata[i] == null ? metadata[0] : metadata[i];
                byte[] label = labels[i] == null ? labels[0] : labels[i];
                Os.chown(file, original.st_uid, original.st_gid);
                Os.chmod(file, original.st_mode & 0777);
                Os.setxattr(file, "security.selinux", label, 0);
            }
        }
    }
    public static void main(String[] args) {
        try {
            require(android.os.Process.myUid() == 0, "E_ROOT");
            require(args.length == 5, "E_ARGUMENT");
            require(args[2].matches("[A-Za-z0-9_.]+"), "E_PACKAGE");
            File directory = new File(args[4]).getCanonicalFile();
            require(directory.isDirectory() && directory.getPath().startsWith("/data/adb/thor_miuicamera/"), "E_STATE_DIR");
            System.setProperty("thor.state", directory.getPath());
            if (args[0].equals("profile")) profile(args[1], args[2], args[3], directory);
            else if (args[0].equals("restore")) restore(args[1], args[2], args[3], directory);
            else if (args[0].equals("icons")) icons(args[2], args[1], args[3], directory);
            else throw new IllegalArgumentException("E_ACTION");
        } catch (Exception e) {
            System.err.println("E_COMPAT_HELPER: " + e.getClass().getSimpleName() + ": " + e.getMessage());
            System.exit(1);
        }
    }
}
