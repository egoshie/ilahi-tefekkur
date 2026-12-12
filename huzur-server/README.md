# Huzur bağımsız backend — ilk altyapı

Bu dizin bir HTTP sunucusu veya production dağıtımı değildir. Node 22.13+ yerleşik SQLite ile çalışan, dış bağımlılığı olmayan oturum/kota depolama katmanıdır. Node 22'de SQLite deneysel uyarı verebilir. `npm test` veya `node --test test/*.test.mjs` ile test edilir.

`accountForVerifiedAppleSubject` ve `issueSession` yalnızca güvenilir sunucu kodundan, Apple identity token imzası, issuer, audience, süre ve tek kullanımlık nonce doğrulamasından sonra çağrılmalıdır. İstemciden gelen Apple subject alanına doğrudan güvenilmez. Oturum tokenları yalnızca SHA-256 özeti olarak saklanır. Başarılı AI yanıtı kotayı tüketir; başarısız veya süresi dolmuş rezervasyon kapasiteyi bırakır. Rezervasyon tamamlama istemciye verilmemeli; AI isteğini yapan sunucuya ait olmalıdır. Şimdilik Premium kontrolü yoktur.

Bu sürüm Firebase verilerini taşımıyor veya üretim kimliklerini değiştirmiyor. Gerçek Apple kimlik doğrulaması, mevcut hesap eşleştirmesi, güvenli token saklama, HTTP katmanı, StoreKit doğrulaması, APNs, AI sağlayıcısı, moderasyon ve yedekleme tamamlanmadan kullanıma açmayın. Veritabanını geçici dosya sisteminde değil kalıcı, erişimi kısıtlı bir dizinde tutun. Mevcut Firebase projesi ve verileri silinmemelidir.
