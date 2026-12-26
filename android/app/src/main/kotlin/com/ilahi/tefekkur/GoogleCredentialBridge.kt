package com.ilahi.tefekkur

import android.app.Activity
import android.os.CancellationSignal
import androidx.core.content.ContextCompat
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.exceptions.GetCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.flutter.plugin.common.MethodChannel

/** Only return a Google ID token to the invoking Flutter engine. Firebase
 * checks the credential for login, explicit linking or reauthentication. */
class GoogleCredentialBridge(private val activity: Activity) {
    private var pending: CancellationSignal? = null

    fun dispose() {
        val active = pending
        pending = null
        active?.cancel()
    }

    fun request(reply: MethodChannel.Result) {
        if (pending != null || activity.isFinishing || activity.isDestroyed) {
            reply.error("BUSY", null, null)
            return
        }
        // google-services generates this resource from the web OAuth client.
        val resource = activity.resources.getIdentifier(
            "default_web_client_id", "string", activity.packageName
        )
        if (resource == 0 || activity.getString(resource).isBlank()) {
            reply.error("OAUTH_CONFIGURATION", null, null)
            return
        }
        val signal = CancellationSignal()
        pending = signal
        val handler = android.os.Handler(activity.mainLooper)
        val timeout = Runnable {
            if (pending === signal) {
                pending = null
                signal.cancel()
                reply.error("AUTH_TIMEOUT", null, null)
            }
        }
        fun complete(token: String?) {
            if (pending !== signal) return
            pending = null
            handler.removeCallbacks(timeout)
            if (token.isNullOrBlank()) reply.error("GOOGLE_CREDENTIAL", null, null)
            else reply.success(token)
        }
        signal.setOnCancelListener { handler.removeCallbacks(timeout) }
        handler.postDelayed(timeout, 110_000L)
        try {
            val option = GetSignInWithGoogleOption.Builder(activity.getString(resource)).build()
            val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
            CredentialManager.create(activity).getCredentialAsync(
                activity, request, signal, ContextCompat.getMainExecutor(activity),
                object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                    override fun onError(e: GetCredentialException) = complete(null)
                    override fun onResult(result: GetCredentialResponse) {
                        val credential = result.credential
                        val token = if (credential is CustomCredential &&
                            credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
                        ) runCatching {
                            GoogleIdTokenCredential.createFrom(credential.data).idToken
                        }.getOrNull() else null
                        complete(token)
                    }
                }
            )
        } catch (_: Exception) {
            complete(null)
        }
    }
}
