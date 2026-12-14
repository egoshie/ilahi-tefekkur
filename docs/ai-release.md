# Huzur Dini Asistanı · 99.99 yayın kontrolü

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
