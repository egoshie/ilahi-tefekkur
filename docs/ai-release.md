# Huzur Dini Asistanı için yayın kontrolü

iOS derlemesi yalnızca uygulamayı App Store Connect’e yükler. Firebase Functions, Firebase AI Logic ayarları ve GitHub Pages ayrı yayımlanır. `huzur-server/ai-engine.mjs` yerel önizlemeye aittir.

## Firebase

- `.firebaserc` ve `lib/firebase_options.dart` aynı projeyi göstermeli. App Check içinde Runner’ın iOS uygulaması için Apple DeviceCheck yapılandırmasını kontrol edin. Uygulama doğrulamasını açık tutun.
- Firebase AI Logic’te Gemini Developer API sağlayıcısının ve `gemini-3.5-flash-lite` erişiminin bu proje için etkin olduğunu doğrulayın. Firebase iOS anahtarının uygulama ve API kısıtlamaları Runner paket kimliğiyle ve kullanılan Firebase hizmetleriyle eşleşmeli. Gemini sunucu anahtarını iOS uygulamasına koymayın.
- Standart hesapların kotasını `europe-west3` bölgesindeki dört çağrılabilir işlev yönetir. Bu işlevlerin çalışma hesabının App Check belirteçlerini doğrulama ve Firestore işlemlerini gerçekleştirme izinlerini kontrol edin. Tamamlanan yanıtlar `freeAiUsage` içindeki `completedCount` alanına yazılır. Geçici rezervasyonlar en geç 15 dakika sonra hesaplama dışı kalır.
- Aşağıdaki komutlar için Node 22, Firebase CLI ve projede dağıtım yetkili bir oturum gerekir. Önce mevcut bölge ve işlev listesini doğrulayın. Farklı bir bölgeye ikinci bir kopya yayımlamayın.

```sh
firebase functions:list --project huzur-ai-20261108-76dccd
npm ci --prefix functions --ignore-scripts
npm run lint --prefix functions
npm test --prefix functions
firebase deploy --project huzur-ai-20261108-76dccd --only functions:getFreeAiQuestionUsage,functions:reserveFreeAiQuestion,functions:completeFreeAiQuestion,functions:releaseFreeAiQuestion
```

## Fiziksel iPhone ile kabul testi

1. Temiz bir misafir oturumunda AI paylaşım onayını reddedin. Soru ve görsel gönderilmemeli. Onaydan sonra reklam öncesi model kontrolü yalnızca sabit bir metin kullanır.
2. Deneme cihazında reklam tamamlandıktan sonra yanıt gelmeden bağlantıyı kesin. Soru taslağı ve ödül korunmalı. Yeniden açıp bağlantıyı kurduğunuzda ikinci reklam olmadan tek yanıt alınmalı. Sayaç yalnızca bir artmalı.
3. Apple ile giriş yapılmış standart deneme hesabında bağlantı kesilince tamamlanan sayı değişmemeli. Üç başarılı metin yanıtından sonra yeni istekte abonelik ekranını doğrulayın.
4. Sunucuda doğrulanmış Huzur Özel hesabıyla metin ve görsel sorun. Reklam ve ücretsiz kota rezervasyonu olmamalı. Hesap değiştirin, önceki hesaba ait konuşmalar görünmemeli.
5. Menüden yeni sohbet açın, önceki konuşmayı tekrar seçin, hafızayı silme işlemini önce iptal edip sonra onaylayın. Uygulama yeniden açıldığında silinen konuşmalar görünmemeli.

Hata araştırmasında yalnızca derleme numarasını, hesap türünü, saati ve ekrandaki kısa kodu kullanın. `AI-device` uygulama doğrulamasını, `AI-session` oturumu, `AI-quota` hesap sayacını, `AI-configuration` model veya hizmet ayarlarını işaret eder. Kimlik belirteçlerini, soru metnini veya fotoğrafları günlüklere eklemeyin.
