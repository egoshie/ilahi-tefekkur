package com.ilahi.tefekkur

import androidx.credentials.CredentialManager
import androidx.credentials.GetCredentialRequest
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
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
    private val reward by lazy { RewardBridge(this) }

    override fun onDestroy() {
        reward.dispose()
        if(::media.isInitialized && RecitationService.bridge.get() === media) {
            RecitationService.bridge.clear()
            stopService(Intent(this,RecitationService::class.java))
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
                    "googleIdToken" -> {
                        val resource = resources.getIdentifier("default_web_client_id", "string", packageName)
                        val client = call.argument<String>("client").orEmpty().ifBlank {
                            if (resource == 0) "" else getString(resource)
                        }
                        if (!client.endsWith(".apps.googleusercontent.com")) {
                            result.error("OAUTH_CONFIGURATION", "Missing web client", null)
                            return@setMethodCallHandler
                        }
                        lifecycleScope.launch {
                            try {
                                val request = GetCredentialRequest.Builder()
                                    .addCredentialOption(GetSignInWithGoogleOption.Builder(client).build()).build()
                                val credential = CredentialManager.create(this@MainActivity)
                                    .getCredential(this@MainActivity, request).credential
                                if (credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                                    result.error("GOOGLE_TYPE", null, null)
                                } else {
                                    result.success(GoogleIdTokenCredential.createFrom(credential.data).idToken)
                                }
                            } catch (_: Exception) { result.error("GOOGLE_LOGIN", null, null) }
                        }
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
                        prefs.edit()
                            .putString("language", call.argument<String>("language") ?: "tr")
                            .putBoolean("pinned", call.argument<String>("source") == "pinned")
                            .putInt("offset", call.argument<Int>("offset") ?: 0)
                            .putString("order", call.argument<List<Int>>("order")?.joinToString(",") ?: prefs.getString("order", ""))
                            .putString("arabic", arabic)
                            .putString("translation", translation)
                            .putString("reference", reference)
                            .putString("badge", badge)
                            .apply()

                        VerseWidgetProvider.pushUpdateAll(applicationContext)

                        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                        val intent = Intent(this, HourlyVerseReceiver::class.java)
                        val pendingIntent = PendingIntent.getBroadcast(
                            this,
                            777,
                            intent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        alarmManager.setInexactRepeating(
                            AlarmManager.RTC,
                            (System.currentTimeMillis() / AlarmManager.INTERVAL_HOUR + 1) * AlarmManager.INTERVAL_HOUR,
                            AlarmManager.INTERVAL_HOUR,
                            pendingIntent
                        )
                        result.success(true)
                    }
                    "stopHourlyLockScreenVerse" -> {
                        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                        val intent = Intent(this, HourlyVerseReceiver::class.java)
                        val pendingIntent = PendingIntent.getBroadcast(
                            this,
                            777,
                            intent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        alarmManager.cancel(pendingIntent)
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
