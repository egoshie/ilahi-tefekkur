package com.ilahi.tefekkur

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONObject

class HourlyVerseReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val work = goAsync()
        kotlin.concurrent.thread {
            try {
                refresh(context)
            } catch (e: Exception) {
                android.util.Log.w("Huzur", "Widget: " + e.javaClass.simpleName)
            } finally {
                work.finish()
            }
        }
    }

    private fun refresh(context: Context) {
        val prefs = context.getSharedPreferences("ilahi_widget_prefs", Context.MODE_PRIVATE)
        if (prefs.getBoolean("pinned", false)) return
        val data = context.assets.open("flutter_assets/assets/data/hourly_verses.json")
            .bufferedReader().use { it.readText() }
        val verses = JSONObject(data).getJSONArray("verses")
        if (verses.length() == 0) return
        val slot = ((System.currentTimeMillis() / 3600000 + prefs.getInt("offset", 0)) % verses.length()).toInt()
        val order = prefs.getString("order", "")?.split(",")
        val index = order?.getOrNull(slot)?.toIntOrNull()?.takeIf { it in 0 until verses.length() } ?: slot
        val row = verses.getJSONObject(index)
        val lang = prefs.getString("language", "tr")
        val meaning = when (lang) { "ar" -> "commentary"; "en" -> "englishShort"; else -> "turkishShort" }
        val citation = when (lang) { "ar" -> "referenceAr"; "en" -> "referenceEn"; else -> "reference" }
        val picked = Triple(row.getString("arabicShort"), row.getString(meaning), row.getString(citation))
        val badge = when (lang) { "ar" -> "إلهام اليوم"; "en" -> "Daily inspiration"; else -> "Günün İlhamı" }
        prefs.edit()
            .putString("arabic", picked.first)
            .putString("translation", picked.second)
            .putString("reference", picked.third)
            .putString("badge", badge)
            .apply()

        VerseWidgetProvider.pushUpdateAll(context)

        val channelId = "lock_screen_hourly_short_verse"
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                badge,
                NotificationManager.IMPORTANCE_LOW
            )
            manager.createNotificationChannel(channel)
        }

        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("${picked.second} (${picked.third})")
            .setContentText(picked.first)
            .setStyle(
                NotificationCompat.BigTextStyle()
                    .bigText("${picked.first}\n\"${picked.second}\" — ${picked.third}")
            )
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setSilent(true)
            .build()

        manager.notify(777, notification)
    }
}
