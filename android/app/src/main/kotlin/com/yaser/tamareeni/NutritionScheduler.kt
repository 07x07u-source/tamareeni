package com.yaser.tamareeni

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.math.BigDecimal
import java.time.*

/** Local records are shared with Drift. All writes are transactional and tombstones survive replay. */
object NutritionScheduler {
    fun deviceZone():String {val zone=ZoneId.systemDefault().id;return if(ZoneId.getAvailableZoneIds().contains(zone))zone else "Asia/Riyadh"}
    private const val MEALS="nutrition_meals_v1"
    private const val DRINKS="nutrition_drinks_v1"
    private fun prefs(c:Context)=c.getSharedPreferences("nutrition_alarms",0)
    fun setPath(c:Context,path:String) {
        val file=File(path).canonicalFile
        require(file.name=="tamareeni.sqlite" && file.path.startsWith(c.filesDir.canonicalPath+File.separator) && file.isFile) { "مسار قاعدة البيانات غير صالح" }
        prefs(c).edit().putString("database",file.path).apply()
    }
    private fun database(c:Context):SQLiteDatabase? {
        val path=prefs(c).getString("database",null) ?: return null
        val file=File(path).canonicalFile
        if(!file.isFile || !file.path.startsWith(c.filesDir.canonicalPath+File.separator)) return null
        return SQLiteDatabase.openDatabase(file.path,null,SQLiteDatabase.OPEN_READWRITE).also { it.execSQL("PRAGMA busy_timeout=5000") }
    }
    private fun rows(db:SQLiteDatabase,kind:String,group:String?=null):List<JSONObject> {
        val args=if(group==null) arrayOf(kind) else arrayOf(kind,group)
        return db.rawQuery("SELECT id,payload FROM records WHERE kind=? AND deleted=0"+(if(group==null) "" else " AND group_key=?"),args).use { cur ->
            val list= mutableListOf<JSONObject>(); while(cur.moveToNext()) list.add(JSONObject(cur.getString(1)).put("id",cur.getString(0)));list
        }
    }
    private fun get(db:SQLiteDatabase,id:String):JSONObject? = db.rawQuery("SELECT payload FROM records WHERE id=? AND deleted=0", arrayOf(id)).use { if(it.moveToFirst()) JSONObject(it.getString(0)).put("id",id) else null }
    private fun exists(db:SQLiteDatabase,id:String):Boolean = db.rawQuery("SELECT 1 FROM records WHERE id=?", arrayOf(id)).use { it.moveToFirst() }
    private fun put(db:SQLiteDatabase,kind:String,row:JSONObject,deleted:Boolean=false) {
        val group=if(row.has("groupKey")&&!row.isNull("groupKey")) row.getString("groupKey") else if(row.has("occurrenceId")&&!row.isNull("occurrenceId")) row.getString("occurrenceId") else null
        val values=ContentValues().apply {
            put("id",row.getString("id"));put("kind",kind);put("status",row.optString("status",""));put("payload",row.toString())
            put("updated",System.currentTimeMillis());put("deleted",if(deleted)1 else 0);put("group_key",group);if(row.isNull("localDate")) putNull("date_key") else put("date_key",row.getString("localDate"))
            if(db.version>=4) put("archive_files",ArchiveAccess.references(db,row))
        }
        // Android 8's system SQLite predates ON CONFLICT ... DO UPDATE.
        val own=!db.inTransaction();if(own) db.beginTransaction()
        try {
            val id=arrayOf(row.getString("id"))
            if(db.update("records",values,"id=?",id)==0 && db.insertWithOnConflict("records",null,values,SQLiteDatabase.CONFLICT_IGNORE)==-1L) db.update("records",values,"id=?",id)
            if(own) db.setTransactionSuccessful()
        } finally {if(own) db.endTransaction()}
    }
    private fun channel(c:Context,id:String,name:String) { (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(NotificationChannel(id,name,NotificationManager.IMPORTANCE_DEFAULT)) }
    fun state(c:Context):Map<String,Any> {
        channel(c,MEALS,"تحضير الوجبات ومواعيدها");channel(c,DRINKS,"الماء والمكملات")
        val n=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val a=c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return mapOf("notifications" to (n.areNotificationsEnabled()&&(Build.VERSION.SDK_INT<33||c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED)),
            "mealsChannel" to (n.getNotificationChannel(MEALS).importance!=NotificationManager.IMPORTANCE_NONE),
            "drinksChannel" to (n.getNotificationChannel(DRINKS).importance!=NotificationManager.IMPORTANCE_NONE),
            "exact" to (Build.VERSION.SDK_INT<31||a.canScheduleExactAlarms()),"zone" to deviceZone())
    }
    fun moment(date:String,time:String,zone:String):Long {
        val wall=LocalDateTime.of(LocalDate.parse(date),LocalTime.parse(time));val z=ZoneId.of(zone)
        val offsets=z.rules.getValidOffsets(wall)
        return if(offsets.isEmpty()) z.rules.getTransition(wall).dateTimeAfter.atZone(z).toInstant().toEpochMilli()
        else wall.atOffset(offsets[0]).toInstant().toEpochMilli()
    }
    private fun quiet(at:Long,settings:JSONObject,zone:String):Boolean {
        if(settings.optString("quietPolicy")=="allow") return false
        val t=Instant.ofEpochMilli(at).atZone(ZoneId.of(zone)).toLocalTime()
        val start=LocalTime.parse(settings.optString("quietStart","23:00"));val end=LocalTime.parse(settings.optString("quietEnd","07:00"))
        return if(start==end) false else if(start<end) t>=start&&t<end else t>=start||t<end
    }
    private fun pending(c:Context,id:String,action:String="deliver"):PendingIntent = PendingIntent.getBroadcast(c,0,
        Intent(c,NutritionReceiver::class.java).setAction(action).setData(Uri.parse("tamareeni-internal://nutrition/$action/${Uri.encode(id)}")).putExtra("event",id),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    private fun number(id:String):Int=10000000+(id.hashCode() and 0x3fffffff) // Alarm identities use their full URI; hash is only the notification tag companion.
    private fun schedule(c:Context,event:JSONObject,exact:Boolean) {
        val id=event.getString("id"); val at=event.getLong("at")
        prefs(c).edit().putString("event:$id",event.toString()).apply()
        val a=c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi=pending(c,id)
        if(exact) {
            try { a.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pi) }
            catch(_:SecurityException) {a.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pi)}
            // Independent approximate safety net if exact access is later revoked; delivery is deduplicated.
            a.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at+10*60000,pending(c,id,"fallback"))
        } else a.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pi)
    }
    private fun cancel(c:Context,id:String) {
        val a=c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        a.cancel(pending(c,id));a.cancel(pending(c,id,"fallback"));prefs(c).edit().remove("event:$id").apply()
    }
    @Synchronized fun reconcile(c:Context) {
        val state=state(c);val exact=state["exact"]==true;val now=System.currentTimeMillis();val desired= mutableSetOf<String>()
        val db=database(c) ?: return
        db.use {
            val settings=get(db,"nutrition_settings") ?: return
            val plan=get(db,"nutrition_plan") ?: return
            val zone=if(settings.optString("zoneMode")=="device") deviceZone() else settings.optString("zone","Asia/Riyadh")
            if(settings.optString("zone")!=zone) {settings.put("zone",zone);put(db,"nutrition_settings",settings)}
            val today=Instant.ofEpochMilli(now).atZone(ZoneId.of(zone)).toLocalDate()
            val workoutSettings=get(db,"settings") ?: JSONObject()
            val appointments = rows(db,"schedule").filterNot { it.optBoolean("planArchived") }
            val days = rows(db,"day").filterNot { it.optBoolean("planArchived") }
            val slots=listOf("breakfast","home_shake","lunch","fruit_snack","dinner")
            db.beginTransaction()
            try {
                for(i in 0..8) {
                    val date=today.plusDays(i.toLong()).toString()
                    val training=if(date<=workoutSettings.optString("scheduledThrough","")) appointments.any{it.optString("date")==date&&it.optString("status")!="skipped"} else days.any{it.optInt("weekday")==LocalDate.parse(date).dayOfWeek.value}
                    val times=plan.getJSONObject(if(training)"trainingTimes" else "restTimes")
                    val snapshots=plan.getJSONObject("resolvedWeekly").getJSONArray(LocalDate.parse(date).dayOfWeek.value.toString())
                    for(index in slots.indices) {
                        val id="n_meal_${date}_${slots[index]}"
                        if(!exists(db,id)) {val time=times.getString(slots[index]);put(db,"nutrition_occurrence",JSONObject().put("id",id).put("localDate",date).put("zone",zone).put("time",time).put("atUtc",moment(date,time,zone)).put("slot",slots[index]).put("snapshot",snapshots.getJSONObject(index)).put("revision",1).put("logRevision",0).put("prepared",false).put("skipped",false).put("trainingDay",training).put("timeCustom",false))}
                        else {val o=get(db,id);if(o!=null&&rows(db,"nutrition_intake",id).isEmpty()) {
                            val changedDay=o.optBoolean("trainingDay")!=training
                            val time=if(changedDay&&!o.optBoolean("timeCustom"))times.getString(slots[index]) else o.getString("time")
                            if(o.optString("zone")!=zone||time!=o.getString("time")) {o.put("time",time).put("zone",zone).put("atUtc",moment(date,time,zone)).put("revision",o.optInt("revision",1)+1)}
                            o.put("trainingDay",training);put(db,"nutrition_occurrence",o)
                        }}
                    }
                }
                db.setTransactionSuccessful()
            } finally {db.endTransaction()}
            for(o in rows(db,"nutrition_occurrence")) {
                val date=o.getString("localDate");if(date<today.toString()||date>today.plusDays(8).toString()) continue
                val id=o.getString("id");val intakes=rows(db,"nutrition_intake",id)
                if(!settings.optBoolean("mealReminders")||o.optBoolean("skipped")||intakes.sumOf{it.optString("servings","0").toBigDecimalOrNull()?:BigDecimal.ZERO}>=BigDecimal.ONE) continue
                val flags=o.optJSONObject("notify") ?: settings.getJSONObject("mealFlags").getJSONObject(o.getString("slot"))
                for(stage in listOf("prepare","start","follow")) {
                    if(!flags.optBoolean(stage)||stage=="follow"&&intakes.isNotEmpty()||stage=="prepare"&&o.optBoolean("prepared")) continue
                    val at=o.getLong("atUtc")+when(stage){"prepare"-> -settings.optLong("leadMinutes",30)*60000;"follow"->30*60000;else->0}
                    val eventId="n_evt_${id}_${stage}_v${o.optInt("revision",1)}_l${o.optInt("logRevision",0)}"
                    val snooze=prefs(c).getString("snooze:$eventId",null)?.let{JSONObject(it)}
                    val scheduledAt=snooze?.getLong("at") ?: at
                    if(scheduledAt<=now||quiet(scheduledAt,settings,o.getString("zone"))||(stage=="prepare"&&scheduledAt>=o.getLong("atUtc"))) continue
                    val chosen=snooze ?: JSONObject().put("id",eventId).put("at",at).put("stage",stage).put("occurrenceId",id).put("revision",o.optInt("revision",1)).put("logRevision",o.optInt("logRevision",0))
                    desired.add(chosen.getString("id"));if(state["notifications"]==true&&state["mealsChannel"]==true) schedule(c,chosen,exact)
                }
            }
            if(state["notifications"]==true&&state["drinksChannel"]==true) {
                for(i in 0..8) {
                    val date=today.plusDays(i.toLong()).toString()
                    if(settings.optBoolean("waterReminders")) {
                        val target=settings.optInt("waterTargetMl",2000).toBigDecimal()
                        val actual=rows(db,"nutrition_fluid").filter{it.optString("localDate")==date&&it.optString("drink")=="water"}.sumOf{it.optString("ml","0").toBigDecimalOrNull()?:BigDecimal.ZERO}
                        if(actual<target) for(time in (settings.optJSONArray("waterTimes")?:JSONArray()).let{a->(0 until a.length()).map{a.getString(it)}}) {
                            val at=moment(date,time,zone);val local=LocalTime.parse(time);val wake=LocalTime.parse(settings.optString("wake","07:00"));val sleep=LocalTime.parse(settings.optString("sleep","23:00"))
                            val awake=if(wake<sleep)local>=wake&&local<sleep else local>=wake||local<sleep
                            if(at>now&&awake&&!quiet(at,settings,zone)) {val id="water_${date}_$time";desired.add(id);schedule(c,JSONObject().put("id",id).put("at",at).put("stage","water"),exact)}
                        }
                    }
                    if(settings.optBoolean("creatineReminder") && rows(db,"nutrition_supplement").none{it.optString("localDate")==date&&it.optString("type")=="creatine"}) {
                        val at=moment(date,settings.optString("creatineTime","15:00"),zone)
                        if(at>now&&!quiet(at,settings,zone)) {val id="creatine_$date";desired.add(id);schedule(c,JSONObject().put("id",id).put("at",at).put("stage","creatine"),exact)}
                    }
                }
            }
            // This rolling renewal persists past the initial week without a foreground service.
            val renewal=JSONObject().put("id","renewal").put("stage","renewal").put("at",now+12*3600000)
            desired.add("renewal");schedule(c,renewal,false)
            for(key in prefs(c).all.keys.filter{it.startsWith("event:")}) {val id=key.removePrefix("event:");if(!desired.contains(id)) cancel(c,id)}
        }
    }
    private fun open(c:Context,route:String,event:String):PendingIntent = PendingIntent.getActivity(c,0,Intent(c,MainActivity::class.java).setAction("nutrition.open").setData(Uri.parse("tamareeni-internal://open/${Uri.encode(event)}")).putExtra("nutritionRoute",route).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    private fun action(c:Context,id:String,action:String):PendingIntent=pending(c,id,action)
    fun test(c:Context) {
        state(c);val n=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) return
        n.notify("nutrition-test",0,Notification.Builder(c,MEALS).setSmallIcon(R.drawable.ic_notification).setContentTitle("تماريني · تجربة تنبيه").setContentText("هذه تجربة فقط؛ لم نسجل أي طعام أو ماء.").setContentIntent(open(c,"/nutrition/settings","test")).setAutoCancel(true).build())
    }
    @Synchronized fun receive(c:Context,intent:Intent) {
        val id=intent.getStringExtra("event") ?: return
        val text=prefs(c).getString("event:$id",null) ?: prefs(c).getString("receipt:$id",null)
        val event=text?.let{JSONObject(it)}
        val now=System.currentTimeMillis();val action=intent.action ?: "deliver"
        val db=database(c) ?: return
        db.use {
            if(action=="undo") {
                db.beginTransaction();try {
                    val intakeId="n_native_$id";val intake=get(db,intakeId)
                    if(intake!=null&&intake.optInt("revision",1)==1) {
                        put(db,"nutrition_intake",intake,true)
                        for(fluid in rows(db,"nutrition_fluid",intakeId)) put(db,"nutrition_fluid",fluid,true)
                        get(db,intake.getString("occurrenceId"))?.let{o->o.put("logRevision",o.optInt("logRevision")+1);put(db,"nutrition_occurrence",o)}
                    }
                    db.setTransactionSuccessful()
                }finally{db.endTransaction()}
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(id,0)
            } else if(event!=null&&event.optString("stage")=="renewal") { /* reconcile below */ }
            else if(event!=null) {
                val stage=event.getString("stage");val settings=get(db,"nutrition_settings") ?: return
                val o=get(db,event.optString("occurrenceId",""));val logs=if(o==null) emptyList() else rows(db,"nutrition_intake",o.getString("id"))
                val valid=o==null || (!o.optBoolean("skipped")&&o.optInt("revision",1)==event.optInt("revision",1)&&o.optInt("logRevision",0)==event.optInt("logRevision",0)&&logs.sumOf{it.optString("servings","0").toBigDecimalOrNull()?:BigDecimal.ZERO}<BigDecimal.ONE)
                if(action=="full") {
                    if(valid&&o!=null&&logs.isEmpty()&&!o.getJSONObject("snapshot").optBoolean("requiresMixConfirmation")) {
                        db.beginTransaction();try {
                            val intakeId="n_native_$id"
                            val fresh=get(db,o.getString("id"))
                            if(!exists(db,intakeId)&&fresh!=null&&rows(db,"nutrition_intake",o.getString("id")).isEmpty()&&fresh.optInt("revision",1)==event.optInt("revision",1)&&fresh.optInt("logRevision",0)==event.optInt("logRevision",0)) {
                                val intake=JSONObject().put("id",intakeId).put("occurrenceId",o.getString("id")).put("groupKey",o.getString("id")).put("localDate",o.getString("localDate")).put("zone",o.getString("zone")).put("atUtc",now).put("servings","1").put("snapshot",o.getJSONObject("snapshot")).put("mixingWaterMl",JSONObject.NULL).put("note","سُجلت من التنبيه؛ ماء الخلط غير مسجل").put("revision",1)
                                put(db,"nutrition_intake",intake)
                                val lines=o.getJSONObject("snapshot").getJSONArray("ingredients")
                                for(i in 0 until lines.length()) {val line=lines.getJSONObject(i);val food=line.getJSONObject("food")
                                    if(line.optString("unit")=="ml"&&food.optString("beverage","none")!="none"&&(line.optString("quantity","0").toBigDecimalOrNull()?:BigDecimal.ZERO)>BigDecimal.ZERO) {
                                        put(db,"nutrition_fluid",JSONObject().put("id","fluid_${intakeId}_${line.getString("id")}").put("groupKey",intakeId).put("sourceId",intakeId).put("source","food").put("drink",food.getString("beverage")).put("ml",line.getString("quantity")).put("localDate",o.getString("localDate")).put("zone",o.getString("zone")).put("atUtc",now))
                                    }
                                }
                                o.put("logRevision",o.optInt("logRevision",0)+1);put(db,"nutrition_occurrence",o)
                            }
                            db.setTransactionSuccessful()
                        }finally{db.endTransaction()}
                        notify(c,id,"تم تسجيل الوجبة","يمكنك التراجع عن هذا التسجيل.","/nutrition/meal/${o.getString("id")}",false,true)
                    } else if(o!=null) notify(c,id,"راجع الكمية الحالية","افتح الوجبة لتسجيل المتبقي؛ لم نضف حصة مكررة.","/nutrition/meal/${o.getString("id")}",false,false)
                } else if(action=="snooze") {
                    val baseId=event.optString("baseId",id.substringBefore("_snooze"))
                    val active=prefs(c).getString("snooze:$baseId",null)?.let{JSONObject(it)}
                    if(valid&&!prefs(c).contains("snoozed:$id")&&o!=null&&(active==null||active.getString("id")==id)) {
                        val at=now+15*60000
                        if(stage!="prepare"||at<o.getLong("atUtc")) {
                            val count=prefs(c).getInt("snoozeCount:$baseId",0)+1
                            val delayed=JSONObject(event.toString()).put("id","${baseId}_snooze_$count").put("baseId",baseId).put("at",at)
                            prefs(c).edit().putBoolean("snoozed:$id",true).putInt("snoozeCount:$baseId",count).putString("snooze:$baseId",delayed.toString()).apply()
                            cancel(c,id);schedule(c,delayed,state(c)["exact"]==true)
                        }
                    }
                    (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(id,0)
                } else if(action=="deliver"||action=="fallback") {
                    val st=state(c);val zone=o?.optString("zone")?:settings.optString("zone","Asia/Riyadh")
                    val stale=now-event.getLong("at")>90*60000 || (stage=="prepare"&&o!=null&&now>=o.getLong("atUtc"))
                    if(now<event.getLong("at")-1000) {schedule(c,event,st["exact"]==true);return}
                    if(valid&&!stale&&!quiet(now,settings,zone)&&st["notifications"]==true&&!prefs(c).contains("delivered:$id")) {
                        prefs(c).edit().putString("receipt:$id",event.toString()).apply()
                        if(o!=null&&settings.optBoolean("mealReminders")&&st["mealsChannel"]==true&&!(stage=="follow"&&logs.isNotEmpty())&&!(stage=="prepare"&&o.optBoolean("prepared"))) {
                            val snapshot=o.getJSONObject("snapshot");val calories=snapshot.getJSONObject("display").getString("kcal")
                            notify(c,id,if(stage=="prepare")"حضّر ${snapshot.getString("name")}" else "موعد ${snapshot.getString("name")}","$calories سعرة مخططة · افتح الوجبة للكميات والتحضير","/nutrition/meal/${o.getString("id")}",logs.isEmpty()&&!snapshot.optBoolean("requiresMixConfirmation"),false)
                        } else if(o==null&&st["drinksChannel"]==true) {
                            if(stage=="water"&&settings.optBoolean("waterReminders")) notify(c,id,"وقت الماء","سجّل فقط ما شربته بالفعل.","/nutrition/water",false,false,DRINKS)
                            if(stage=="creatine"&&settings.optBoolean("creatineReminder")) notify(c,id,"تذكير الكرياتين","راجع ملصق المنتج وسجّل الجرعة الفعلية.","/nutrition/water",false,false,DRINKS)
                        }
                        prefs(c).edit().putLong("delivered:$id",now).apply()
                    }
                }
            }
        }
        c.sendBroadcast(Intent("${c.packageName}.NUTRITION_CHANGED").setPackage(c.packageName))
        reconcile(c)
        // Keep only recent action receipts; current notifications retain a bounded seven-day undo window.
        val p=prefs(c);val editor=p.edit();for((key,value) in p.all) if(key.startsWith("delivered:")&&value is Long&&now-value>7*86400000L) {val old=key.removePrefix("delivered:");editor.remove(key).remove("receipt:$old").remove("snoozed:$old")};editor.apply()
    }
    private fun notify(c:Context,id:String,title:String,body:String,route:String,full:Boolean,undo:Boolean,channel:String=MEALS) {
        val n=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) return
        val b=Notification.Builder(c,channel).setSmallIcon(R.drawable.ic_notification).setContentTitle(title).setContentText(body).setStyle(Notification.BigTextStyle().bigText(body)).setContentIntent(open(c,route,id)).setAutoCancel(true)
        if(undo) b.addAction(Notification.Action.Builder(null,"تراجع",action(c,id,"undo")).build())
        else if(channel==MEALS) {
            if(full) b.addAction(Notification.Action.Builder(null,"أكلتها كاملة",action(c,id,"full")).build())
            b.addAction(Notification.Action.Builder(null,"كمية مختلفة",open(c,route,"${id}_quantity")).build())
            b.addAction(Notification.Action.Builder(null,"تأجيل 15 دقيقة",action(c,id,"snooze")).build())
        }
        n.notify(id,0,b.build())
    }
}
class NutritionReceiver:BroadcastReceiver() {
    override fun onReceive(context:Context,intent:Intent) {
        if(!ArchiveAccess.unlocked(context)) return
        val pending=goAsync()
        Thread {try {if(intent.action in listOf(Intent.ACTION_BOOT_COMPLETED,Intent.ACTION_TIME_CHANGED,Intent.ACTION_TIMEZONE_CHANGED,Intent.ACTION_MY_PACKAGE_REPLACED,AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED)) NutritionScheduler.reconcile(context) else NutritionScheduler.receive(context,intent)} catch(e:Exception) {android.util.Log.e("TamareeniNutrition","Reconciliation failed",e)} finally{pending.finish()}}.start()
    }
}
