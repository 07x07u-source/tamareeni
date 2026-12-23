package com.yaser.tamareeni

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** No notification may expose or mutate private data before owner verification. */
object ArchiveAccess {
    fun unlocked(c: Context): Boolean = try {
        val path = c.getSharedPreferences("nutrition_alarms",0).getString("database",null)
            ?: File(c.filesDir,"tamareeni.sqlite").path
        val file = File(path).canonicalFile
        if (!file.isFile || !file.path.startsWith(c.filesDir.canonicalPath+File.separator)) false
        else SQLiteDatabase.openDatabase(file.path,null,SQLiteDatabase.OPEN_READONLY).use { db ->
            db.rawQuery("SELECT key,value FROM archive_meta WHERE key IN ('access_verified','access_email')",null).use { q ->
                val values=mutableMapOf<String,String>()
                while(q.moveToNext()) values[q.getString(0)]=q.getString(1)
                values["access_verified"]=="1" && BuildConfig.OWNER_EMAIL.isNotEmpty() && values["access_email"]==BuildConfig.OWNER_EMAIL
            }
        }
    } catch(_:Exception) { false }

    /** Media references already retained by Dart are frozen into native writes. */
    fun references(db: SQLiteDatabase, row: JSONObject): String {
        val files=JSONObject();val missing=JSONArray();val names=mutableSetOf<String>()
        val pattern=Regex("^(photos|labels|exports)/[A-Za-z0-9_-][A-Za-z0-9_.-]*\\.(jpg|jpeg|png|tamareeni|json|csv)$")
        fun walk(value:Any?) {
            when(value) {
                is String -> if(pattern.matches(value)) names.add(value)
                is JSONObject -> value.keys().forEach { walk(value.opt(it)) }
                is JSONArray -> for(i in 0 until value.length()) walk(value.opt(i))
            }
        }
        walk(row)
        for(name in names) db.rawQuery("SELECT hash FROM archive_paths WHERE path=?",arrayOf(name)).use {
            if(it.moveToFirst()) files.put(name,it.getString(0)) else missing.put(name)
        }
        return JSONObject().put("files",files).put("missing",missing).toString()
    }
}
