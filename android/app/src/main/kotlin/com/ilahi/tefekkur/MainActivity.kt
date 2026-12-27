package com.ilahi.tefekkur

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.ilahi.tefekkur/native_bridge"

    private lateinit var media: MethodChannel
    private val google = GoogleCredentialBridge(this)
    private val reward by lazy { RewardBridge(this) }

    override fun onDestroy() {
        reward.dispose()
        google.dispose()
        if(::media.isInitialized && RecitationService.bridge.get() === media) {
            RecitationService.bridge.clear()
            stopService(Intent(this,RecitationService::class.java))
        }
        verseBridge?.setMethodCallHandler(null)
        verseBridge=null
        super.onDestroy()
    }

    private var verseBridge: MethodChannel? = null
    private fun selected(intent: Intent?): String? =
        intent?.takeIf { it.action == VerseWidgetProvider.OPEN }
            ?.getStringExtra("ayahKey")?.takeIf { it.matches(Regex("[0-9]{1,3}:[0-9]{1,3}")) }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        selected(intent)?.let {
            setIntent(intent)
            verseBridge?.invokeMethod("verseChanged", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        HourlyVerseReceiver.cleanLegacy(applicationContext)
        verseBridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ilahi.tefekkur/verse").also { bridge ->
            bridge.setMethodCallHandler { call, response ->
                if(call.method!="take") response.notImplemented()
                else {
                    val key = selected(intent)
                    intent?.removeExtra("ayahKey")
                    response.success(key)
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ilahi.tefekkur/google")
            .setMethodCallHandler { call, reply ->
                if (call.method == "credential") google.request(reply) else reply.notImplemented()
            }

        media=MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"com.ilahi.tefekkur/media")
        RecitationService.bridge=java.lang.ref.WeakReference(media)
        media.setMethodCallHandler { call,result ->
            when(call.method) {
                "updateNowPlaying" -> result.success(runCatching {
                    val playing=call.argument<Boolean>("isPlaying")==true
                    val intent=Intent(this,RecitationService::class.java).apply {
                        putExtra("title",call.argument<String>("title"))
                        putExtra("artist",call.argument<String>("artist"))
                        putExtra("playing",playing)
                        putExtra("next",call.argument<Boolean>("hasNext")==true)
                        putExtra("full",call.argument<Boolean>("fullSurah")==true)
                        putExtra("rate",call.argument<Number>("rate")?.toFloat()?:1f)
                        putExtra("duration",((call.argument<Number>("durationSeconds")?.toDouble()?:0.0)*1000).toLong())
                        putExtra("position",((call.argument<Number>("elapsedSeconds")?.toDouble()?:0.0)*1000).toLong())
                    }
                    if(playing && Build.VERSION.SDK_INT>=26 && !RecitationService.active) {
                        startForegroundService(intent)
                    } else if(playing || RecitationService.active) startService(intent)
                    true
                }.getOrDefault(false))
                "clearNowPlaying" -> result.success(stopService(Intent(this,RecitationService::class.java)))
                "saveImageToGallery" -> {
                    val bytes=call.argument<ByteArray>("bytes")
                    if(Build.VERSION.SDK_INT<29 || bytes==null || bytes.size>32000000) {
                        result.success(false)
                    } else Thread {
                        val ok=runCatching {
                            val values=android.content.ContentValues().apply {
                                put("_display_name","Huzur-${System.currentTimeMillis()}.png")
                                put("mime_type","image/png")
                                put("is_pending",1)
                            }
                            val uri=contentResolver.insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values)!!
                            try {
                                contentResolver.openOutputStream(uri)!!.use { it.write(bytes) }
                                values.clear()
                                values.put("is_pending",0)
                                check(contentResolver.update(uri,values,null,null)==1)
                            } catch(e:Exception){contentResolver.delete(uri,null,null);throw e}
                            true
                        }.getOrDefault(false)
                        runOnUiThread { result.success(ok) }
                    }.start()
                }
                "shareToInstagramStory","shareToWhatsAppDirect" -> result.success(false) // system chooser fallback
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "configureContextualAds" -> result.success(runCatching {
                        com.unity3d.ads.UnityAds.userConsent = false
                        com.unity3d.ads.UnityAds.userOptOut = true
                        com.unity3d.ads.UnityAds.nonBehavioral = true
                        true
                    }.getOrDefault(false))
                    "prepareRewardedAdAttribution" -> result.success(hasWindowFocus())
                    "loadRewarded", "showRewarded", "showRewardedPin" -> reward.run(call,result)
                    "reportRewarded" -> result.success(runCatching {
                        startActivity(Intent(Intent.ACTION_SENDTO,
                            android.net.Uri.parse("mailto:huzurapp@outlook.com?subject=Huzur%20Rewarded_Android")))
                        true
                    }.getOrDefault(false))
                    "getLocalTimeZone" -> result.success(java.util.TimeZone.getDefault().id)
                    "openExternalUrl", "openWikiRevision" -> result.success(runCatching {
                        val url = if (call.method == "openWikiRevision") {
                            val lang = call.argument<String>("lang")
                            require(lang in listOf("tr","ar","en"))
                            val page = call.argument<Number>("page")!!.toLong()
                            val rev = call.argument<Number>("revision")!!.toLong()
                            require(page > 0 && rev > 0)
                            "https://$lang.wikipedia.org/w/index.php?curid=$page&oldid=$rev"
                        } else {
                            val raw = call.argument<String>("url")!!
                            require(raw in listOf("https://egoshie.github.io/ilahi-tefekkur/privacy.html",
                                "https://egoshie.github.io/ilahi-tefekkur/eula.html",
                                "https://play.google.com/store/account/subscriptions"))
                            raw
                        }
                        startActivity(Intent(Intent.ACTION_VIEW,android.net.Uri.parse(url)))
                        true
                    }.getOrDefault(false))
                    "prepareAssistantImage" -> {
                        val bytes = call.arguments as? ByteArray
                        Thread {
                            val jpeg = runCatching { bytes?.let { Photo.jpeg(it) } }.getOrNull()
                            runOnUiThread { result.success(jpeg) }
                        }.start()
                    }
                    "openMaps" -> {
                        val url = call.argument<String>("url")
                        if (url == null || !url.startsWith("https://www.google.com/maps/")) {
                            result.success(false)
                        } else {
                            result.success(runCatching {
                                startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
                                true
                            }.getOrDefault(false))
                        }
                    }
                    "enableHourlyLockScreenVerse" -> {
                        val arabic = call.argument<String>("arabic") ?: ""
                        val translation = call.argument<String>("translation") ?: ""
                        val reference = call.argument<String>("reference") ?: ""
                        val badge = call.argument<String>("badge") ?: "SAATLİK KISA AYET"

                        val prefs = getSharedPreferences("ilahi_widget_prefs", Context.MODE_PRIVATE)
                        val pinned = call.argument<String>("source") == "pinned"
                        synchronized(VerseWidgetProvider::class.java) {
                        prefs.edit()
                            .putString("ayahKey",call.argument<String>("ayahKey"))
                            .putBoolean("enabled", true)
                            .putString("language", call.argument<String>("language") ?: "tr")
                            .putBoolean("pinned", pinned)
                            .putInt("offset", call.argument<Int>("offset") ?: 0)
                            .putString("order", call.argument<List<Int>>("order")?.joinToString(",") ?: prefs.getString("order", ""))
                            .putString("arabic", arabic)
                            .putString("translation", translation)
                            .putString("reference", reference)
                            .putString("badge", badge)
                            .apply()

                        VerseWidgetProvider.pushUpdateAll(applicationContext)

                        HourlyVerseReceiver.schedule(applicationContext, !pinned)
                        }
                        result.success(true)
                    }
                    "stopHourlyLockScreenVerse" -> {
                        getSharedPreferences("ilahi_widget_prefs", Context.MODE_PRIVATE)
                            .edit().putBoolean("enabled", false).apply()
                        HourlyVerseReceiver.schedule(applicationContext, false)
                        result.success(true)
                    }
                    "scheduleExactAdhan" -> {
                        val id = call.argument<Int>("id") ?: 101
                        val prayerName = call.argument<String>("prayerName") ?: "Namaz"
                        val triggerAtMillis = call.argument<Long>("triggerAtMillis") ?: System.currentTimeMillis()
                        val maqam = call.argument<String>("maqam") ?: "Hicaz Makamı"

                        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                        val intent = Intent(this, PrayerAlarmReceiver::class.java).apply {
                            putExtra("prayerName", prayerName)
                            putExtra("maqam", maqam)
                        }
                        val pendingIntent = PendingIntent.getBroadcast(
                            this,
                            id,
                            intent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )

                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                alarmManager.setExactAndAllowWhileIdle(
                                    AlarmManager.RTC_WAKEUP,
                                    triggerAtMillis,
                                    pendingIntent
                                )
                            } else {
                                alarmManager.setExact(
                                    AlarmManager.RTC_WAKEUP,
                                    triggerAtMillis,
                                    pendingIntent
                                )
                            }
                            result.success(true)
                        } catch (e: SecurityException) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
