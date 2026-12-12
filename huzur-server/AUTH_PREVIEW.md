# Apple kimlik ve oturum önizlemesi (18.0 aşama 2)

Bu çalışma sadece yerel geliştirme içindir; mevcut Huzur uygulaması hâlâ eski kimlik servisini kullanır. Mevcut kullanıcı ve Premium kayıtları taşınmadı. Gerçek Apple hesabı ile uçtan uca test edilmedi; testler yerel RSA anahtarları ve sentetik tokenlarla yapılır.

Node 22.13+ ile `npm test`. İsteğe bağlı yerel çalıştırma: `HUZUR_AUTH_PREVIEW=1 HUZUR_PREVIEW_DB=./preview.sqlite node auth-preview.mjs`. Yalnızca 127.0.0.1 dinler; internete açmayın, ters proxy bağlamayın ve üretim veritabanını kullanmayın.

- POST /v1/auth/challenge: JSON {} ile beş dakikalık tek kullanımlık nonce.
- POST /v1/auth/apple: nonce ve identityToken. Native Apple isteğinde nonce değeri bire bir aynı olmalıdır. Sabit Apple JWKS adresi, RS256, issuer, bundle ID, iat, exp, nonce ve sub doğrulanır. Yerel oturum bir saat geçerlidir.
- GET /v1/me ve GET /v1/ai/quota: Bearer oturumu.
- POST /v1/auth/logout: JSON {}, Bearer oturumunu iptal eder.
- GET /health: yerel önizleme durumu.

Üretim öncesi zorunlu: Apple authorization code değişimi ve yenileme/iptal tokenlarının şifreli saklanması; uygulama içi hesap silme ve Apple token iptali; mevcut Firebase UID/Apple subject eşleştirmesinin güvenli ve doğrulanmış migrasyonu; TLS, dağıtık hız sınırı, App Attest ve istemci Keychain entegrasyonu; gerçek Apple/iPhone testi. Apple satın alma doğrulaması, topluluk, bildirim ve AI üretimi bu önizlemede yoktur. Kota yalnızca okunabilir; istemciye rezervasyon tamamlama yetkisi verilmez.

Apple referansları: https://developer.apple.com/documentation/signinwithapple/verifying-a-user ve https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple .
