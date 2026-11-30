import android.content.ContentValues;
import android.database.DatabaseUtils;
import android.database.sqlite.SQLiteDatabase;
import android.system.Os;
import org.json.JSONObject;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/** Device sandbox tests; never opens the real launcher's database. */
public final class ThorCompatibilityTest {
    private static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    private static void save(File f, String s) throws Exception { Files.write(f.toPath(), s.getBytes(StandardCharsets.UTF_8)); }
    private static void row(SQLiteDatabase db, String name, int profile) {
        ContentValues values = new ContentValues();
        values.put("componentName", name); values.put("profileId", profile);
        values.put("icon", new byte[]{1,2,3}); values.put("label", "test");
        db.insertOrThrow("icons", null, values);
    }
    public static void main(String[] args) throws Exception {
        File base = new File(args[0]); check(base.mkdirs());
        File icons = new File(base,"icons"); check(icons.mkdir());
        File path = new File(base,"test-icons.db");
        SQLiteDatabase db = SQLiteDatabase.openOrCreateDatabase(path, null);
        db.execSQL("CREATE TABLE icons(componentName TEXT,profileId INTEGER,icon BLOB,label TEXT,PRIMARY KEY(componentName,profileId))");
        row(db,"com.android.camera/com.android.camera.Camera",0);
        row(db,"com.android.camera/.Alias",0);
        row(db,"com.example.camera/.Main",0);
        row(db,"com.android.camera/com.android.camera.Camera",10);
        db.close();
        Os.chown(path.getPath(),20000,20000); Os.chmod(path.getPath(),0640);
        byte[] originalLabel = Os.getxattr(path.getPath(),"security.selinux");
        ThorCompatibility.refreshIcons(path,"0",icons);
        check(Os.stat(path.getPath()).st_uid==20000 && Os.stat(path.getPath()).st_gid==20000);
        check((Os.stat(path.getPath()).st_mode & 0777)==0640);
        check(java.util.Arrays.equals(originalLabel,Os.getxattr(path.getPath(),"security.selinux")));
        db = SQLiteDatabase.openDatabase(path.getPath(),null,SQLiteDatabase.OPEN_READONLY);
        check(DatabaseUtils.longForQuery(db,"SELECT count(*) FROM icons",null)==2);
        check(DatabaseUtils.longForQuery(db,"SELECT count(*) FROM icons WHERE profileId=10",null)==1);
        db.close(); check(new File(icons,"camera-icon-rows.json").length()>0);
        File unknown = new File(base,"unknown.db");
        db = SQLiteDatabase.openOrCreateDatabase(unknown,null);
        db.execSQL("CREATE TABLE something_else(value TEXT)"); db.execSQL("INSERT INTO something_else VALUES ('keep')"); db.close();
        try { ThorCompatibility.refreshIcons(unknown,"0",icons); throw new AssertionError(); }
        catch (android.database.sqlite.SQLiteException expected) { }
        db = SQLiteDatabase.openDatabase(unknown.getPath(),null,SQLiteDatabase.OPEN_READONLY);
        check(DatabaseUtils.longForQuery(db,"SELECT count(*) FROM something_else",null)==1); db.close();
        System.out.println("PASS: exact camera rows only; other app/profile retained; unknown schema unchanged");

        File profiles = new File(base,"profiles"); check(profiles.mkdir());
        File current = new File(base,"current.json"), cli = new File(base,"fake-ksud");
        save(current,"{\"key\":\"com.android.camera\",\"uid\":12345,\"allow_su\":false,\"stored\":true,\"non_root\":{\"use_default\":true,\"umount_modules\":true}}");
        save(cli,"#!/system/bin/sh\ncase \"$2\" in get) cat '"+current+"';; set) cp \"$3\" '"+current+"';; *) exit 1;; esac\n");
        check(cli.setExecutable(true,true));
        ThorCompatibility.main(new String[]{"profile",cli.getPath(),"com.android.camera","12345",profiles.getPath()});
        JSONObject updated = new JSONObject(new String(Files.readAllBytes(current.toPath()),StandardCharsets.UTF_8));
        check(!updated.getBoolean("allow_su"));
        check(!updated.getJSONObject("non_root").getBoolean("use_default"));
        check(!updated.getJSONObject("non_root").getBoolean("umount_modules"));
        check(new File(profiles,"com.android.camera-12345.json").isFile());
        System.out.println("PASS: public CLI adapter updates targeted non-root policy and saves original");
        ThorCompatibility.main(new String[]{"restore",cli.getPath(),"com.android.camera","12345",profiles.getPath()});
        JSONObject restored = new JSONObject(new String(Files.readAllBytes(current.toPath()),StandardCharsets.UTF_8));
        check(restored.getJSONObject("non_root").getBoolean("use_default"));
        check(restored.getJSONObject("non_root").getBoolean("umount_modules"));
        System.out.println("PASS: CLI original policy restored and read back");
    }
}
