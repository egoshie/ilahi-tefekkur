# Huzur AI — aşama 3, yerel önizleme

Firebase kullanmayan metin üretim katmanı. Sağlayıcı arayüzü değiştirilebilir; örnek adaptör doğrudan Gemini HTTPS API kullanır. Model ve anahtar sunucu operatörünün yapılandırmasıdır; herhangi bir modelin erişilebilir veya ücretsiz olduğu varsayılmaz. Gerçek API çağrısı, faturalandırma ve iOS entegrasyonu bu aşamada yapılmadı.

Varsayılan kapalı. Yerel auth preview içinde HUZUR_AI_PREVIEW=1, HUZUR_AI_MODEL ve GEMINI_API_KEY ortam değişkenleriyle etkinleştirilebilir. Sırlar kaynak koduna veya istemciye koyulmaz. Üretimde kullanılmaz; gerçek kullanıcı verisi gönderilmez. Önce gizlilik bildirimi ve açık kullanıcı onayı, güvenli hesap migrasyonu ve sağlayıcı şartları doğrulanmalı.

POST /v1/ai/ask: Bearer oturumu ve JSON requestId, question, consentVersion (huzur-ai-preview-v1). Bu sürümde onay sürümü yalnızca önizleme protokolünün bir parçasıdır; gerçek kullanıcı onayı kayıt sistemi değildir. İstemciden premium, model, sistem talimatı ve başka alanlar kabul edilmez. Başarılı yanıt 3 soruluk hesap kotasını tüketir, başarısız yanıt rezervasyonu bırakır. Tekrar istek kimliği yeni çağrı yapmaz. Metin 4000 karakter ile sınırlı. Görsel, sohbet geçmişi, premium istisnası, üretim moderasyonu ve kalıcı hesap geçişi henüz yoktur. Sunucu loopback üzerinde kalmalıdır.

Testler: npm test. Sahte model adaptörü kullanılır; gerçek dış istek veya ücret oluşmaz.
