# ArchiveTune iOS — Spotify Edition (v2.0)

YouTube Music tabanlı, reklamsız, açık kaynaklı iOS müzik uygulaması.

## Düzeltilen Kritik Hatalar
1. **GitHub Actions `Build iOS IPA` Derleme Hatası (`HiddenPlayerManager.swift`):** `setupSilentKeepAlivePlayer()` içinde `let` sabitlerinin `&` (inout) operatörü ile geçilmesi Swift derleme hatasına yol açıyordu. Güvenli little-endian `withUnsafeBytes` serileştirmesi ile düzeltildi.
2. **Thread-Safety & Crash Önleme (`YouTubeManager.swift`):** Paralel ağ isteklerinden aynı diziye yazma yarış durumu (`data race`) seri `DispatchQueue` ile giderildi.
3. **Kapak Görseli Karışması & Takılma (`ImageLoader.swift`, `HomeViewController.swift`):** `NSCache` tabanlı önbellekli görsel yükleyici ve hücre yeniden kullanım iptali eklendi.
4. **Kilit Ekranı & Arka Plan Oynatma (`HiddenPlayerManager.swift`):** `MPNowPlayingInfoCenter` süre/kapak ezilme hatası, `webView` pencereye bağlanma zamanlaması ve ses kesintisi (arama/alarm) sonrası devam etme mantığı düzeltildi.
5. **CI/CD Sağlamlaştırma (`.github/workflows/build.yml`, `project.yml`):** `-sdk iphoneos -destination 'generic/platform=iOS'` ve `SWIFT_VERSION: "5.0"` eklendi.

## Eklenen Spotify Özellikleri
- **Beğenilen Şarkılar (Liked Songs):** Oynatıcıda, mini oynatıcıda ve tüm menülerde kalp ikonu ile tek dokunuşta beğenme.
- **Özel Çalma Listeleri:** Yeni çalma listesi oluşturma, şarkı ekleme/çıkarma, sürükleyerek sıralama, tüm listeyi çevrimdışı indirme.
- **Sıra Yönetimi (Up Next Queue):** Sıradaki Çal (Play Next), Sıraya Ekle (Add to Queue), sürükleyerek yeniden sıralama, kaydırarak silme ve temizleme.
- **Akıllı Karıştırma (Smart Shuffle) & Otomatik Çalma (Autoplay / Radyo):** 3 kademeli karıştırma (Kapalı → Karıştır → Akıllı Karıştırma ✨) ve Şarkı Radyosu.
- **Crossfade (0–12 sn), Gapless & Ses Normalizasyonu:** Yumuşak şarkı geçişleri ve dengeli ses düzeyi.
- **6 Bantlı Ekolayzer (13 Hazır Profil):** Flat, Bass Booster, Rock, Pop, Electronic, Hip-Hop, Vocal Booster, Podcast vb.
- **Uyku Zamanlayıcısı (Sleep Timer):** 5 dk – 1 saat veya "Şarkı Sonu" seçeneği, canlı geri sayım ve yumuşak ses kısarak durdurma.
- **Çalma Hızı (0.5x – 2.0x):** Hız seçici.
- **Keşfet & Arama Sekmesi:** 12 renkli tür/ruh hali kartı, son aramalar geçmişi, Şarkı/Çalma Listesi filtreleri.
- **Your Wrapped (Dinleme İstatistikleri):** Toplam dinleme dakikası, en çok dinlenen şarkılar/sanatçılar, en aktif saat dilimi ve paylaşılabilir Wrapped görsel kartı.
- **Şarkı Sözü Paylaşım Kartı:** Aktif şarkı sözlerinden Spotify tarzı görsel kart oluşturup paylaşma ve sözleri kopyalama.
- **Yerel Ses Dosyası İçe Aktarma (Local Files):** iOS Dosyalar uygulamasından MP3/M4A/WAV/FLAC içe aktarma ve çevrimdışı oynatma.
- **Sanatçı Sayfası & Takip:** Her şarkıdan sanatçı sayfasına gitme, takip etme ve sanatçının en popüler parçalarını karışık çalma.
- **AirPlay / Ses Çıkış Cihazı Seçici:** Oynatıcı alt çubuğunda `AVRoutePickerView`.
- **Gizli Oturum (Private Session) & Veri Tasarrufu (Data Saver).**

## GitHub'a Yükleme ve IPA Derleme
1. Bu klasördeki `project.yml`, `.github/workflows/build.yml` ve `Sources/` klasörünü `KayraYusuf3619/Archivetune-IOS` repona kopyalayıp `main` dalına push et.
2. GitHub **Actions** sekmesinde **Build iOS IPA** iş akışı otomatik çalışıp `ArchiveTune-IPA` artifact'ini oluşturacaktır.
3. İnen `ArchiveTune.ipa` dosyasını Sideloadly ile iPhone'una yükleyebilirsin.
