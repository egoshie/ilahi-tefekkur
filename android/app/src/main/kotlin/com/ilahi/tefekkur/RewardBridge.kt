package com.ilahi.tefekkur

import android.app.Activity
import android.os.Handler
import android.os.Looper
import com.unity3d.ads.*
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Tokens are per show. Ordinary plays never carry a previous reservation. */
class RewardBridge(private val activity: Activity) {
    private val main = Handler(Looper.getMainLooper())
    private val placement = "Rewarded_Android"
    private var pending: MethodChannel.Result? = null
    private var ad: RewardedAd? = null

    private fun finish(request: MethodChannel.Result, value: String) {
        main.post {
            if (pending === request) {
                pending = null
                request.success(value)
            }
        }
    }

    fun dispose() { ad = null; pending?.let { finish(it,"closed") } }

    fun run(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null || activity.isFinishing || activity.isDestroyed) {
            result.success("unavailable")
            return
        }
        val pin = call.method == "showRewardedPin"
        val token = if (pin) call.argument<String>("token") else null
        if ((if(pin) call.argument<String>("placement") else call.arguments) != placement ||
            (pin && (token == null || !token.matches(Regex("[a-f0-9]{48}"))))) {
            result.success("invalid")
            return
        }
        pending = result
        val load = call.method == "loadRewarded"
        main.postDelayed({ finish(result,"timeout") }, if(load) 20000L else 180000L)
        try {
            if (load) {
                ad = null
                RewardedAd.load(LoadConfiguration.Builder(placement).build(),
                    object : LoadListener<RewardedAd> {
                        override fun onAdLoaded(item: RewardedAd?, error: UnityAdsError?) {
                            main.post {
                                if (pending === result) {
                                    ad = if(error == null) item else null
                                    finish(result, if(ad != null) "loaded" else "no_fill")
                                }
                            }
                        }
                    })
                return
            }
            val item = ad
            ad = null
            if (item == null) { finish(result,"not_loaded"); return }
            val config = ShowConfiguration.Builder()
            if (token != null) config.withCustomRewardString(token)
            item.show(activity,config.build(),object: RewardedShowListener {
                private var rewarded = false
                override fun onStarted(ad:RewardedAd) {}
                override fun onClicked(ad:RewardedAd) {}
                override fun onRewarded(ad:RewardedAd) { rewarded = true }
                override fun onFailed(ad:RewardedAd,error:UnityAdsError) { finish(result,"failed") }
                override fun onCompleted(ad:RewardedAd,state:ShowFinishState) {
                    finish(result,if (state == ShowFinishState.COMPLETED && rewarded) "earned" else "skipped")
                }
            })
        } catch (_: Exception) { finish(result,"unavailable") }
    }
}
