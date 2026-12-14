# Huzur Dini Asistanı · 100.0 yayın kontrolü

Uygulama Firebase AI Logic üzerinden Gemini’ye bağlanır. Bu sürümde misafirler Apple ile giriş ekranını görür. Standart hesaplarda ücretsiz soru kotası bulunmaz. Her tamamlanmış metin yanıtı bir reklam hakkı tüketir. StoreKit tarafından doğrulanmış Huzur Özel üyeleri metin ve görsel gönderebilir.

## Bağlantı ve gizlilik

- Firebase konsolunda mevcut iOS paket kimliğini, Apple oturumunu, DeviceCheck kaydını, App Check yaptırımını, AI Logic sağlayıcısını ve `gemini-3.5-flash-lite` erişimini kontrol edin. İstemciye özel Gemini anahtarı eklemeyin.
- Paylaşım onayı verilmeden kullanıcı içeriği modele gönderilmemeli. Reklamdan önce model kontrolü sabit “Huzur” metnini sayar. Görsel dosyaları geçmişe yazılmaz.
- Eski kota işlevlerini eski istemciler için koruyun. Bu sürümü çıkarmak için işlevleri veya Firebase projesini değiştirmeyin. Yerel önizleme ve deneysel S2S dalı üretim hattına bağlı değildir.
- Reklam hakkı bu cihazdaki hesap için saklanır. Bu mekanizma cihazlar arasında eşitleme veya sunucuda reklam tamamlama kanıtı sağlamaz.

## Fiziksel iPhone

1. Misafir oturumunda mesaj alanı ve reklam açılmamalı. Apple ile giriş yapıp aktarım onayını reddedin. Taslağın gönderilmediğini kontrol edin.
2. Standart test hesabında modeli erişilemez hale getirdiğinizde reklam başlamamalı. Reklamı atlamak soru göndermemeli.
3. Reklamı tamamlayıp yanıt ulaşmadan ağı kesin. Uygulamayı aynı hesapla yeniden açın. Hak korunmalı, başarılı tek yanıttan sonra yeni soru tekrar reklam gerektirmeli.
4. Premium ile reklamsız metin ve tek görsel deneyin. İkinci eşzamanlı isteği, hesap değişimini, yeni sohbeti, geçmişe dönüşü, onayı geri çekmeyi ve hafıza silmeyi kontrol edin. Bir hesabın verileri diğerinde görünmemeli.
5. App Check, erişim, zaman aşımı ve geçersiz yanıt hatalarını ayırt edin. Soru, görsel, işlem verisi ve kimlik belirteçlerini hata raporlarına eklemeyin.

## Üretim güvenliği ve maliyet sınırları

- İstemci, Apple ile açılmış Firebase oturumunu ve DeviceCheck ile App Check belirtecini kontrol eder. `countTokens` ve `generateContent` için sınırlı kullanımlı belirteç ister. İstemci kontrolleri değiştirilmiş bir uygulamanın doğrudan çağrılarını sunucuda engellemez. Yerel ödül kaydı hiçbir sunucu işlemine yetki vermez. Eski kota fonksiyonları doğrudan AI Logic trafiğini sınırlamaz.
- [Firebase AI Logic üretim kontrol listesine](https://firebase.google.com/docs/ai-logic/production-checklist) göre konsolda App Check istek dağılımını ve yaptırımı, kullanıcı ve proje hız sınırlarını, erişilebilen modelleri, API kısıtlarını, harcama tavanı desteğini ve fatura uyarılarını doğrulayın. Model kontrolü de istektir. Uyarılar tek başına harcamayı durdurmaz. Soru ve görsel gövdelerini izleme günlüklerine eklemeyin.
- Sunucu düzeyinde tek kullanımlık reklam kanıtı gerekiyorsa önce ayrı bir test ortamında sunucunun ürettiği kısa ömürlü rastgele işlem numarasını hesap ve özellikle eşleyin. Unity'ye kimlik veya içerik göndermeyin. Unity panelinde bu ürün ve yerleşim için desteklenen imzalı ödül bildirimini doğrulayın. İmza, oyun, yerleşim, benzersiz olay ve süre doğrulaması olmadan hak yazmayın. Yinelenen olaylar için benzersizlik kısıtı kullanın.
- Tek bir yetkili sunucu yolunda Firebase oturumu, App Check, hız ve maliyet sınırı uygulayın. Hak ayırma, başarılı yanıtta bir kez tüketme ve başarısızlıkta iade atomik olmalı. Aynı istek kimliğinde ikinci model çağrısını önleyin. Premium istisnası için Apple imzalı işlem, ortam ve hesap sahipliğini doğrulayın. Uygulama içi StoreKit erişimi bu servise bağlanmamalı. Doğrudan istemci yolu açıkken sunucunun reklam kuralını zorunlu kıldığı varsayılamaz. Bu geçiş ayrıca dağıtım ve geri dönüş planı gerektirir.
