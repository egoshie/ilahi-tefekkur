# Direct APNs — sandbox preview

A server-side module for Apple ES256 provider tokens, cached for 50 minutes, and a reusable TLS HTTP/2 sandbox transport. Test notification content is generic and fixed. No credentials are included, no endpoint is exposed, and no real notification is sent by CI. Tests use a generated local P-256 key and mock transport. Apple accepting a request does not prove a device displayed it.

The existing Flutter Firebase Messaging service and iOS entitlements are unchanged. The current release entitlements specify production; TestFlight uses production APNs, not this sandbox adapter.

Before production: establish an operator-controlled APNs key and environment, native permission/token callbacks, per-account device registration and logout/permission revocation, migration of existing notification preferences, encrypted/restricted token storage, opt-in settings, deduplicated event queue with conservative retry handling and stale-token cleanup, authenticated server deployment and real device testing. Do not expose a push-send endpoint to clients or send without the user's consent. Keep notification payloads free of private community content. Do not confuse FCM registration tokens with APNs device tokens. Namaz local notifications remain unchanged.

Apple documentation:
- https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns
- https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns
- https://developer.apple.com/documentation/usernotifications/handling-notification-responses-from-apns

Run npm test in huzur-server with Node 22.13+.
