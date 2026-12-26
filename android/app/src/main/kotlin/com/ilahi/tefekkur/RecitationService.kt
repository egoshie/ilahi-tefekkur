package com.ilahi.tefekkur

import android.app.*
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/** Native lock-screen controls. Only the Dart player owns audio and the playback queue. */
class RecitationService : Service() {
    companion object {
        const val CHANNEL = "huzur_recitation"
        const val ID = 42202
        var bridge = WeakReference<MethodChannel>(null)
        var active = false
        var starting = false
    }
    private lateinit var session: MediaSession
    private lateinit var manager: NotificationManager
    private var lastNotification = ""
    private fun send(name:String, value:Double?=null) {
        bridge.get()?.invokeMethod(name,value) ?: run { if(bridge.get()==null) stopSelf() }
    }
    override fun onCreate() {
        super.onCreate()
        manager=getSystemService(NotificationManager::class.java)
        if(Build.VERSION.SDK_INT>=26) manager.createNotificationChannel(
            NotificationChannel(CHANNEL,"Huzur · Kur’an",NotificationManager.IMPORTANCE_LOW))
        session=MediaSession(this,CHANNEL)
        session.setCallback(object:MediaSession.Callback(){
            override fun onPlay()=send("remotePlay")
            override fun onPause()=send("remotePause")
            override fun onStop()=send("remoteStop")
            override fun onSkipToNext()=send("remoteNext")
            override fun onSkipToPrevious()=send("remotePrev")
            override fun onSeekTo(pos:Long)=send("remoteSeek",pos.toDouble()/1000)
        })
        session.isActive=true
        active=true
        starting=false
    }
    override fun onStartCommand(intent:Intent?, flags:Int, startId:Int):Int {
        if (intent==null) {stopSelf();return START_NOT_STICKY}
        if(intent.action=="remotePlay" || intent.action=="remotePause"){
            send(intent.action!!)
            return START_NOT_STICKY
        }
        val title=intent.getStringExtra("title").orEmpty()
        val artist=intent.getStringExtra("artist").orEmpty()
        val duration=intent.getLongExtra("duration",0)
        val playing=intent.getBooleanExtra("playing",false)
        val full=intent.getBooleanExtra("full",true)
        val next=intent.getBooleanExtra("next",false)
        val rate=intent.getFloatExtra("rate",1f)
        val pos=intent.getLongExtra("position",0)
        val key="$title|$artist|$duration|$playing"
        val actions=PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP or
            PlaybackState.ACTION_SEEK_TO or (if(!full) PlaybackState.ACTION_SKIP_TO_PREVIOUS else 0L) or
            (if(!full && next) PlaybackState.ACTION_SKIP_TO_NEXT else 0L)
        session.setPlaybackState(PlaybackState.Builder().setActions(actions).setState(
            if(playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
            pos,if(playing)rate else 0f,SystemClock.elapsedRealtime()).build())
        if(lastNotification!=key) {
            session.setMetadata(MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE,title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST,artist)
                .putLong(MediaMetadata.METADATA_KEY_DURATION,duration).build())
            val launch=PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val transport=PendingIntent.getService(this, if(playing)1 else 2,
                Intent(this,RecitationService::class.java).apply {
                    action=if(playing)"remotePause" else "remotePlay"
                },PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val builder=if(Build.VERSION.SDK_INT>=26) Notification.Builder(this,CHANNEL) else Notification.Builder(this)
            val note=builder.setSmallIcon(android.R.drawable.ic_media_play)
                .setOnlyAlertOnce(true).setShowWhen(false).setContentIntent(launch)
                .setOngoing(playing).setContentTitle(title).setContentText(artist)
                .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0))
                .addAction(if(playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    if(playing) "Ⅱ" else "▶",transport).build()
            if(playing) startForeground(ID,note)
            else { stopForeground(STOP_FOREGROUND_DETACH);manager.notify(ID,note) }
            lastNotification=key
        }
        return START_NOT_STICKY
    }
    override fun onTaskRemoved(rootIntent:Intent?) {send("remoteStop");stopSelf()}
    override fun onDestroy(){
        active=false
        starting=false
        session.release()
        manager.cancel(ID)
        super.onDestroy()
    }
    override fun onBind(intent:Intent?):IBinder?=null
}
