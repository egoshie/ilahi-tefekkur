# AI S2S reward staging — not a shipping build

Base: Huzur 1.0.0+20.2, commit eed36c4 (green development validation).
This branch contains the first server-side reward verification stage. Do not
merge or deploy it to production yet. It intentionally does not change the
working 20.2 client or turn off its local reward flow.

## Implemented

- Apple-authenticated, App Check protected ticket creation and status lookup.
- Random per-ad SID; no account UID or prompt is passed to Unity.
- Unity signed GET callback verification with all parameters, constant-time
  comparison, and transactional replay rejection by unique hashed offer ID.
- Firestore rules already reject all direct client access.
- Pending tickets expire after 24 hours. An earned ticket can be recovered by
  the same signed-in account; it is not yet connected to AI generation.

## External prerequisites

Unity Ads Support must enable S2S redeem callbacks for iOS Game ID 800527360,
placement BP_Rewarded_iOS, and confirm the actual HTTPS callback URL and secret.
Use a separate staging Firebase project first, not production. Obtain the URL
from the deployed function output. Do not share the signing secret in chat,
source control or the Flutter application.

Official documentation:
https://docs.unity.com/en-us/grow/ads/mediation/s2s-redeem-callbacks
https://firebase.google.com/docs/ai-logic/auth-mode

## Remaining release blockers

1. Register the Unity callback, set UNITY_AI_REWARD_SECRET in Secret Manager,
   and test actual callback parameter shapes and delivery latency.
2. Pass a server-issued ticket as the Unity SDK serverId from the AI flow only.
   Restore pending/earned ticket state on relaunch and poll for confirmation.
3. Implement an authenticated server AI generation endpoint with atomic
   reserve/complete/release and idempotent response recovery. It must check the
   actual production Premium entitlement source; never trust a client bool.
   Avoid relying on Firebase AI Logic preview triggers alone: streaming and
   Live requests can bypass those triggers. Disable unguarded direct model
   access only after the replacement path works and older versions are handled.
4. Define cleanup of expired tickets, account deletion and offer retention.
5. Validate real device, expiry, duplicate callbacks, concurrent sends, skipped
   ads, model failures and account switching before production rollout.

Do not launch an App Store upload from this staging branch. The green 20.2
release branch remains separate.
