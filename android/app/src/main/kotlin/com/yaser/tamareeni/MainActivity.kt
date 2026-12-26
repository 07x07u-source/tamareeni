package com.yaser.tamareeni

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.os.*
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.util.*

class MainActivity : FlutterActivity() {
    private var nutritionChannel: MethodChannel? = null
    private var nutritionRoute: String? = null
    private var nutritionReady=false
    private var nutritionRegistered=false
    private val nutritionChanges=object:BroadcastReceiver() {override fun onReceive(c:Context,i:Intent) {nutritionChannel?.invokeMethod("changed",null)}}
    private fun routeFrom(intent:Intent?) {
        val route=intent?.getStringExtra("nutritionRoute")
        if(route!=null && route.startsWith("/nutrition") && route.length<300) {nutritionRoute=route;if(nutritionReady){nutritionChannel?.invokeMethod("route",route);nutritionRoute=null}}
    }
    override fun onNewIntent(intent:Intent) {super.onNewIntent(intent);setIntent(intent);routeFrom(intent)}
    @Suppress("DEPRECATION") private fun navigationPolicy() {
        if(Build.VERSION.SDK_INT>=30) {
            window.insetsController?.let { it.systemBarsBehavior=android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE;it.hide(android.view.WindowInsets.Type.navigationBars()) }
        } else window.decorView.systemUiVisibility=android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE or android.view.View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or android.view.View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or android.view.View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
    }
    override fun onResume() {super.onResume();window.decorView.post { navigationPolicy();nutritionChannel?.invokeMethod("changed",null) }}
    override fun onDestroy() {if(nutritionRegistered) unregisterReceiver(nutritionChanges);super.onDestroy()}
    private var pending: MethodChannel.Result? = null
    private var exportPath: String? = null
    private fun gymState(): Map<String, Any> {
        val state = (getSystemService(ACTIVITY_SERVICE) as ActivityManager).lockTaskModeState
        return mapOf("supported" to true, "pinned" to (state != ActivityManager.LOCK_TASK_MODE_NONE), "state" to state)
    }
    private fun guardExternalPicker() {
        if (gymState()["pinned"] == true) throw IllegalStateException("أوقف وضع النادي قبل فتح منتقي ملفات خارج التطبيق.")
    }
    override fun popSystemNavigator(): Boolean {
        // Flutter's root Back must not finish this Activity while it is pinned.
        // Internal route navigation and Android's explicit unpin gesture remain.
        return if (gymState()["pinned"] == true) true else super.popSystemNavigator()
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        nutritionChannel=MethodChannel(engine.dartExecutor.binaryMessenger,"tamareeni/nutrition")
        routeFrom(intent)
        val filter=IntentFilter("$packageName.NUTRITION_CHANGED")
        if(Build.VERSION.SDK_INT>=33) registerReceiver(nutritionChanges,filter,Context.RECEIVER_NOT_EXPORTED) else registerReceiver(nutritionChanges,filter)
        nutritionRegistered=true
        window.decorView.setOnApplyWindowInsetsListener { _,insets ->
            val bottom=if(Build.VERSION.SDK_INT>=30) {if(insets.isVisible(android.view.WindowInsets.Type.navigationBars())) insets.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars()).bottom else 0} else @Suppress("DEPRECATION") insets.systemWindowInsetBottom
            nutritionChannel?.invokeMethod("bars",bottom/resources.displayMetrics.density.toDouble());insets
        }
        nutritionChannel?.setMethodCallHandler { call,result ->
            try {
                when(call.method) {
                    "zone" -> result.success(NutritionScheduler.deviceZone())
                    "sync" -> {
                        NutritionScheduler.setPath(this,(call.arguments as Map<*,*>)["path"] as String)
                        Thread {try {NutritionScheduler.reconcile(this);val state=NutritionScheduler.state(this);runOnUiThread {result.success(state)}} catch(e:Exception){runOnUiThread{result.error("NUTRITION",e.message,null)}}}.start()
                    }
                    "takeRoute" -> {nutritionReady=true;result.success(nutritionRoute);nutritionRoute=null}
                    "permission" -> {
                        if(pending!=null) {result.error("BUSY","هناك طلب مفتوح بالفعل",null)}
                        else if(Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) {pending=result;requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),52)}
                        else result.success((getSystemService(NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled())
                    }
                    "exactSettings" -> {guardExternalPicker();if(Build.VERSION.SDK_INT>=31) startActivity(Intent(android.provider.Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,android.net.Uri.parse("package:$packageName")));result.success(null)}
                    "notificationSettings" -> {guardExternalPicker();startActivity(Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE,packageName));result.success(null)}
                    "test" -> {NutritionScheduler.test(this);result.success(null)}
                    "navigationPolicy" -> {navigationPolicy();result.success(null)}
                    else -> result.notImplemented()
                }
            }catch(e:Exception){result.error("NUTRITION",e.message,null)}
        }
        MethodChannel(engine.dartExecutor.binaryMessenger,"tamareeni/device").setMethodCallHandler { call,result ->
            try {
                val args = call.arguments as? Map<*,*> ?: emptyMap<String,Any>()
                when(call.method) {
                    "privacyLock" -> {(getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancelAll();result.success(null)}
                    "gymState" -> result.success(gymState())
                    "gymStart" -> {
                        if ((getSystemService(KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked) throw IllegalStateException("افتح قفل الهاتف أولًا.")
                        try {
                            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            if (gymState()["pinned"] != true) startLockTask()
                        } catch (e: Exception) {
                            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            throw e
                        }
                        result.success(gymState()) // Android confirmation may still be pending.
                    }
                    "gymStop" -> {
                        if (gymState()["pinned"] == true) stopLockTask()
                        window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(gymState())
                    }
                    "clock" -> { val mono=SystemClock.elapsedRealtime(); val wall=System.currentTimeMillis(); val boot=android.provider.Settings.Global.getInt(contentResolver,"boot_count",0).toLong()*10000000L; result.success(mapOf("wallMs" to wall,"monoMs" to mono,"bootMs" to boot)) }
                    "permission" -> {
                        if (Build.VERSION.SDK_INT>=33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) {
                            pending=result; requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),52)
                        } else result.success((getSystemService(NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled())
                    }
                    "alarm" -> { val alarm=JSONObject(args); if(alarm.optBoolean("repeatWeekly")) Alarms.next(alarm); Alarms.schedule(this,alarm); result.success(null) }
                    "cancel" -> { Alarms.cancel(this,(args["id"] as Number).toInt()); result.success(null) }
                    "pick" -> {
                        guardExternalPicker()
                        if(pending!=null) { result.error("BUSY","منتقي ملفات مفتوح بالفعل",null); return@setMethodCallHandler }
                        pending=result
                        val intent=Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(if(args["image"]==true) "image/*" else "*/*")
                        startActivityForResult(intent,50)
                    }
                    "export" -> {
                        guardExternalPicker()
                        if(pending!=null) { result.error("BUSY","منتقي ملفات مفتوح بالفعل",null); return@setMethodCallHandler }
                        pending=result; exportPath=args["path"] as String
                        startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(args["mime"] as String).putExtra(Intent.EXTRA_TITLE,args["name"] as String),51)
                    }
                    else -> result.notImplemented()
                }
            } catch(e:Exception) { pending=null; result.error("DEVICE",e.message,null) }
        }
    }
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==52) { pending?.success(grantResults.isNotEmpty()&&grantResults[0]==PackageManager.PERMISSION_GRANTED); pending=null }
    }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=50&&requestCode!=51) return
        val callback=pending ?: return; pending=null
        val uri=data?.data
        if(resultCode!=RESULT_OK||uri==null) { callback.success(if(requestCode==51) false else null); return }
        Thread {
            try {
                if(requestCode==51) {
                    File(exportPath!!).inputStream().use { input -> contentResolver.openOutputStream(uri,"wt")!!.use { output -> input.copyTo(output) } }
                    runOnUiThread { callback.success(true) }
                } else {
                    val target=File(cacheDir,"picked_${UUID.randomUUID()}")
                    contentResolver.openInputStream(uri)!!.use { input -> target.outputStream().use { out ->
                        val buffer=ByteArray(64*1024); var total=0L
                        while(true) { val n=input.read(buffer); if(n<0) break; total+=n; if(total>256L*1024*1024) throw IllegalArgumentException("الملف أكبر من 256 ميجابايت"); out.write(buffer,0,n) }
                    } }
                    runOnUiThread { callback.success(target.absolutePath) }
                }
            } catch(e:Exception) { runOnUiThread { callback.error("FILE",e.message,null) } }
        }.start()
    }
}

object Alarms {
    private fun pending(context:Context,id:Int):PendingIntent = PendingIntent.getBroadcast(context,id,Intent(context,AlarmReceiver::class.java).putExtra("id",id),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    fun cancel(context:Context,id:Int) {
        (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(pending(context,id))
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(id)
        context.getSharedPreferences("alarms",0).edit().remove(id.toString()).apply()
    }
    fun schedule(context:Context,args:JSONObject) {
        val id=args.getInt("id"); val at=args.getLong("at")
        if(at<=System.currentTimeMillis()) { cancel(context,id); return }
        context.getSharedPreferences("alarms",0).edit().putString(id.toString(),args.toString()).apply()
        val manager=context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        // Inexact alarms avoid exact-alarm permission; UI countdown uses elapsedRealtime.
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pending(context,id))
    }
    fun restore(context:Context) {
        val prefs=context.getSharedPreferences("alarms",0)
        for((key,value) in prefs.all) {
            try {
                val args=JSONObject(value as String)
                if(args.optBoolean("repeatWeekly")) { next(args); schedule(context,args) }
                else if (args.optLong("at") > System.currentTimeMillis()) {
                    schedule(context,args)
                } else { cancel(context,key.toInt()) } // Expired alarms must never replay.
            } catch(_:Exception) { prefs.edit().remove(key).apply() }
        }
    }
    fun next(args:JSONObject) {
        val cal=Calendar.getInstance(TimeZone.getTimeZone(args.optString("zone","Asia/Riyadh")))
        cal.set(Calendar.HOUR_OF_DAY,args.getInt("hour")); cal.set(Calendar.MINUTE,args.getInt("minute")); cal.set(Calendar.SECOND,0); cal.set(Calendar.MILLISECOND,0)
        val dartDay=args.getInt("weekday"); val androidDay=if(dartDay==7) 1 else dartDay+1
        while(cal.get(Calendar.DAY_OF_WEEK)!=androidDay || cal.timeInMillis<=System.currentTimeMillis()) cal.add(Calendar.DAY_OF_MONTH,1)
        args.put("at",cal.timeInMillis)
    }
}
class AlarmReceiver:BroadcastReceiver() {
    override fun onReceive(context:Context,intent:Intent) {
        if(!ArchiveAccess.unlocked(context)) return
        val id=intent.getIntExtra("id",-1); val prefs=context.getSharedPreferences("alarms",0)
        val text=prefs.getString(id.toString(),null) ?: return
        try {
            val args=JSONObject(text); val now=System.currentTimeMillis(); val at=args.getLong("at")
            if(now<at-1000) { Alarms.schedule(context,args); return }
            if(id!=1 || now-at<5*60*1000) {
                val manager=context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if(Build.VERSION.SDK_INT<33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED) {
                    val sound=args.optBoolean("sound",true); val vibration=args.optBoolean("vibration",true)
                    val channelId="workout_${sound}_${vibration}"
                    val channel=NotificationChannel(channelId,"تنبيهات تماريني",NotificationManager.IMPORTANCE_DEFAULT)
                    if(!sound) channel.setSound(null,null); channel.enableVibration(vibration); manager.createNotificationChannel(channel)
                    val open=PendingIntent.getActivity(context,0,Intent(context,MainActivity::class.java),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    manager.notify(id,Notification.Builder(context,channelId).setSmallIcon(com.yaser.tamareeni.R.drawable.ic_notification).setContentTitle(args.getString("title")).setContentText(args.getString("body")).setContentIntent(open).setAutoCancel(true).build())
                }
            }
            if(args.optBoolean("repeatWeekly")) { Alarms.next(args); Alarms.schedule(context,args) } else prefs.edit().remove(id.toString()).apply()
        } catch(_:Exception) { prefs.edit().remove(id.toString()).apply() }
    }
}
class BootReceiver:BroadcastReceiver() { override fun onReceive(context:Context,intent:Intent) { if(ArchiveAccess.unlocked(context)) Alarms.restore(context) } }
