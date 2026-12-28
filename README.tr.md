<div align="center">

<img src="docs/icon.png" width="112" alt="">

# BannerlordML

**Mount & Blade II: Bannerlord'u Apple silikonlu Mac'lerde oyna ve modla.**

[![CI](https://github.com/cnrozkn/BannerlordML/actions/workflows/ci.yml/badge.svg)](https://github.com/cnrozkn/BannerlordML/actions/workflows/ci.yml)
[![Lisans](https://img.shields.io/badge/lisans-Apache--2.0-blue)](LICENSE)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black)

[English](README.md) · Türkçe

</div>

https://github.com/user-attachments/assets/41fb65a3-7aed-4a90-99e6-0be37f187c8d

Bannerlord'un Mac sürümü yok, Mac'teki Steam de onu kurmuyor. BannerlordML, Windows oyununun ihtiyaç duyduğu her şeyi hazırlar, oyunu kendi hesabınla Steam'e indirtir ve modlarını yönetir. Tek uygulama, tek Kur düğmesi.

**[BannerlordML'yi indir](https://github.com/cnrozkn/BannerlordML/releases/latest)** · ücretsiz, açık kaynak, Apple onaylı

> **Erken sürüm.** Yazıldığı Mac'te (MacBook Air M4, macOS 27) çalışıyor: 65 GB'lık indirme dahil sıfırdan modlu sefere kadar. Oyun başka bir Mac'te henüz oynanmadı. Başka Mac'lerde yalnız kurulumu denedik: GitHub'ın macOS 15 ve 26 yüklü Mac'lerinde, Steam'in giriş penceresine kadar. Sen denersen [nasıl gittiğini yaz](https://github.com/cnrozkn/BannerlordML/issues/new/choose).

## Ne yapar

- **Oyunu kurar.** Wine, DirectX'i Metal'e çeviren grafik katmanı, Windows için Steam, oyun ve mod desteği tek seferde kurulur. İstediğin an durdur, kaldığı yerden sürer.
- **Mod bulur.** Steam Atölyesi'nde uygulamanın içinden ara, **Ekle**'ye bas: Steam modu, ihtiyaç duyduğu modlarla birlikte görünmeden indirir; mod kendiliğinden açılır. Oyunun eski sürümü için yapılmış modları eklemeden önce söyler. Nexus Mods da orada: **Edin**'e bas, modun sayfasından indir; dosya gelir gelmez uygulama kurar. Nexus'tan gelen bir modun güncellemesi çıkınca da söyler.
- **Modları yönetir.** Modları açıp kapat, abonelikten çık ya da bir `.zip`, `.7z`, `.rar` dosyasını pencereye bırak. Yüklenme sırası modların bildirdiği kurallardan çıkar, gerisini sürükleyerek değiştirebilirsin.
- **Oynamadan önce uyarır.** Eksik gereksinimler, çakışmalar, eski oyun sürümü için yapılmış modlar ve Mac'te çöktüğünü gördüğümüz modlar.
- **Seferleri ayrı tutar.** Her profilin kendi modları ve kendi sancağı vardır; sancak, oyundaki klanının renklerini taşır.
- **Mod listesi paylaşır.** Bir profilin modlarını küçük bir dosya ya da metin olarak kaydet. Açan kişi aynı profili, eksik modların bağlantılarıyla birlikte alır.
- **Kayıtlarını korur.** Her başlangıçtan önce yedekler; her kaydın modlarının seninkinden farkını gösterir.
- **İnternetsiz oynatır.** Trende ya da uçakta uygulama Steam'i kendiliğinden çevrimdışı açar, Atölye modların da çalışır. Oyunun bağlantı varken bir kez açılmış olması gerekir. [Nasıl çalışıyor](docs/offline.md) (İngilizce).
- **Donan açılışı atlatır.** Oyun yaklaşık otuz açılışta bir, ekrana bir şey gelmeden donar. Uygulama bunu fark edip oyunu yeniden başlatır.
- **Modları çevirir.** Modların çoğu yalnız İngilizcedir. Tek tıkla macOS onları oynadığın dile çevirir; dil bir kez indikten sonra internetsiz, Mac'inde. (macOS 26 ya da sonrası ve hızlı motor gerekir.) Uygulama ona oyunun kendi sözlerini öğretir ("party" parti değil birlik olur), emin olmadığını İngilizce bırakır. [Nasıl çalışıyor](docs/translation.md) (İngilizce).
- **Doğrudan sefere döner.** Kaydın yanındaki **Devam Et**'e bas, oyun o seferde açılsın.
- **Grafikleri ayarlar.** İşlemcine, belleğine ve ekranına göre hesaplanan üç hazır ayar. Oynadıktan sonra haritadaki ve savaşlardaki kare hızını gösterir. Yavaşsa ölçtüğüne uyan tek bir değişiklik önerir; işe yarayıp yaramadığını bir sonraki oturum gösterir.
- **Daha hızlı .NET ile çalıştırır.** Bannerlord, Xbox sürümü için yanında ikinci bir .NET getirir. Uygulama oyunu Wine'ın kendi .NET'i yerine onunla başlatır: 11 modlu seferimiz 37 yerine 27 saniyede açıldı, oyun 600 MB daha az bellek kullandı. Kare hızı yaklaşık aynı kalıyor. Oyun böyle açılışta çökerse uygulama kendiliğinden eski yola döner. [Nasıl çalışıyor](docs/engine.md) (İngilizce).
- **Mac'i serin tutar.** Oyun bir sonraki kareyi beklerken de çizerkenki kadar güç yakar. Uygulama kare hızını macOS'a tutturur: bizim Mac'te işlemcinin gücü yarıya indi: haritada 7,9 yerine 4,2 W, savaşta 7,6 yerine 3,7 W, yine 60 kareyle. Modlarla oynarken, başka uygulamaya geçince oyun kendiliğinden yavaşlar. [Neden ve nasıl](docs/heat.md) (İngilizce).
- **Retina ekranını doldurur.** Oyun, MacBook ekranının piksellerinin her yönde yarısını görür; macOS görüntüyü büyütür. Uygulama bütün pikselleri Apple'ın MetalFX'iyle doldurur, görüntü belirgin biçimde keskinleşir. Bizim Mac'te kare başına 1,6 ms tutuyor; bunun çok geldiği Mac'lerde kapalı başlar. [Nasıl çalışıyor](docs/display.md) (İngilizce).
- **Belleği oyuna bırakır.** Steam'in mağazası ve kütüphanesi, kimse görmese de oyunun yanında 2 GB'tan fazla yer tutan bir tarayıcıdır. Uygulama, Steam giriş yapınca onu kapatır: bizim Mac'te Steam 2,6 GB'tan 270 MB'a indi. İstersen her açılıştaki 16 saniyelik logoları da atlar.
- **Seferini korur.** Steam modları sormadan günceller. Uygulama son sorunsuz oturumundaki sürümleri saklar, neyin değiştiğini söyler ve tek tıkla önceki sürüme döner. Kayıtlarının kullandığı bir modu kaldırmadan önce sorar. İstersen Bannerlord'un kendisini de seferin bitene kadar aynı sürümde tutar; güncellemeyi istediğinde Steam ortada görünmeden kurar.
- **Sefer günlüğü tutar.** Her seferin altını, askeri ve tımarı gün gün; paylaşmak için resmi de var.
- **Çökmeleri açıklar.** Oyunun günlüğünü okur, sorumlu görünen modun adını verir. Günlük bir şey söylemiyorsa **Yardım → Bul**, oyunu giderek daha az modla başlatıp suçluyu bulur.
- **Kendini günceller.** Uygulamanın yeni sürümü çıkınca ana sayfada yazar. **Güncelle**'ye bas, birkaç saniye sonra yenisi açılır. Uygulama yalnız kendisini imzalayan Apple geliştiricisinin imzaladığı sürümü kabul eder.
- **Mac tarafını bilir.** Düşük Güç Modu oyunu yavaşlattığında ve F1–F9 emir vermek yerine parlaklığı değiştirdiğinde söyler.

Ekran görüntüleri [İngilizce sayfada](README.md).

## Kurulum

1. [Son sürümden](https://github.com/cnrozkn/BannerlordML/releases/latest) `BannerlordML.dmg` dosyasını indir, aç ve uygulamayı **Applications** klasörüne sürükle.
2. Uygulamayı aç, **Kur**'a bas.
3. Açılan pencerede Steam'e giriş yap. Uygulama parolanı hiç görmez. macOS, BannerlordML'nin ağındaki aygıtları bulmasına izin isteyebilir: Steam diğer aygıtlarını arıyordur, izin vermeyebilirsin.
4. İndirme kendiliğinden başlar, Steam ortada görünmez. Bitene kadar Mac'in prize takılı kalsın.

### Gerekenler

- Apple silikonlu bir Mac, macOS 15 ya da sonrası
- Steam hesabında Bannerlord
- Seçeceğin APFS biçimli bir diskte 85 GB boş yer. En az 70 GB'ı şu anda gerçekten boş olmalı: Steam, macOS'in ileride sileceği dosyaları boş saymaz

Yalnız tek bir Mac'te oynandı: MacBook Air M4 (24 GB), macOS 27.2.1, Bannerlord v1.5.7.

## Steam ve hesabın

Buradaki Steam, Valve'ın kendi programıdır ve Valve'dan iner. Girişi onun kendi penceresinde yaparsın, sahip olduğun oyunu o indirir. Uygulama bunun etrafında Valve'ın onaylamadığı işler yapar: Steam'i gözden uzak tutar, oynarken mağaza tarayıcısını kapatır, Atölye modları için bastığın **Ekle** ve **Abonelikten Çık** düğmelerini Steam'e penceresini açmadan iletir.

Valve'ın [Abonelik Sözleşmesi](https://store.steampowered.com/subscriber_agreement/) Steam'i yöneten izinsiz yazılımları ve otomasyonu yasaklar, bunlar için hesabı kısıtlama hakkını da saklı tutar (4.B-4.D). Böyle bir uygulamanın buna girip girmediğini söylemez. Uygulamayı geliştirdiğimiz hesapta bugüne kadar sorun çıkmadı; ama bu tek bir hesap, seninki için söz veremeyiz.

## Oyun güncellenince

Oyunu Steam günceller. Uygulama bekleyen güncellemeyi görür, yarım kalmış bir güncellemeyle oyunu başlatmaz; güncellemeden sonra da yazarı yeni sürümü henüz belirtmemiş açık modları listeler. Yeni sürümle ilk başlangıçtan önce kayıtların yedeklenir.

Güncelleme bir modu bozarsa onu kapat ya da yazarını bekle. Oyunu Mac'te bozarsa düzeltme BannerlordML güncellemesiyle gelir ve uygulama oyun ortamını yenilemeyi önerir.

## Performans

Yukarıdaki MacBook Air'de, 1920×1080 ve %85 çözünürlükle ölçtüklerimiz: sefer haritasında yaklaşık 49, meydan savaşında 58, iki tarafta 160'ar askerli kuşatmada 42 FPS. Büyük kuşatmalarda sınır işlemcidir; en çok asker sayısını düşürmek işe yarar. İlk savaş, başındaki yarım dakikada takılabilir.

MacBook Air'de fan yok, ısınınca yavaşlar. 11 modla ve 60 FPS sınırıyla bir buçuk saatlik oyunda savaşlar ilk on dakika 59, sonrasında ortalama 49 FPS ile, harita çoğunlukla 35-45 FPS ile çalıştı. Oynayan kişi bunu fark etmedi. [Isı hakkında (İngilizce)](docs/heat.md).

## Bilinen sınırlar

- Çok oyunculu mod denenmedi. BattlEye hile koruması kullanıyor, çalışacağına güvenme.
- Bir Steam hesabı iki yerde birden çevrimiçi kalamaz. Oynamadan önce Mac için Steam'i kapat.
- More Trait Info v1.3.1.1, hızlı motor kapalıyken oyunu açılışta çökertiyor.
- Parolalı ya da parçalara bölünmüş `.rar` arşivleri ile eski biçimin "solid" türü uygulamada açılmıyor. Onları başka bir uygulamayla açıp çıkan klasörü pencereye bırak.

## Kaldırma

**Ayarlar → Oyunu kaldır** oyunu, Steam'i ve uygulamanın indirdiği diğer her şeyi Çöp Sepeti'ne taşır. Kayıtların, ayarların ve mod profillerin kalır, yeniden kurarsan geri gelir. Onları da silmek için `~/Library/Application Support/BannerlordML` klasörünü (ya da seçtiğin yeri), sonra uygulamayı sil. Kurulum Apple'ın Rosetta'sını da kurmuş olabilir; onu başka uygulamalar da kullanır.

## Kendin derlemek için

Xcode 26.4 ya da sonrası gerekir.

```bash
scripts/build-app.sh   # dist/BannerlordML.app
swift test
```

Kodun düzeni, karşılaştığımız Wine sorunları ve çözümleri [İngilizce sayfada](README.md#building-it-yourself), katkı kuralları [CONTRIBUTING.md](CONTRIBUTING.md) dosyasında.

## Teşekkür

[Wine](https://www.winehq.org); büyük bölümünü yazan ve CrossOver'daki sürümün kaynağını yayımlayan [CodeWeavers](https://www.codeweavers.com); derleme tarifleriyle yol gösteren [GabLeRoux](https://github.com/GabLeRoux/macos-crossover-wine-cloud-builder) ve [Unbound](https://github.com/unfresh25/Unbound); uygulamanın ilk günlerini borçlu olduğu [Sikarugir](https://github.com/Sikarugir-App) derlemeleri; [DXMT](https://github.com/3Shain/dxmt), [BUTR](https://github.com/BUTR) ekibinin mod araçları ve dinamik çözünürlük donmasını belgeleyen [bottled-bannerlord](https://github.com/allbutgold/bottled-bannerlord). Uygulamanın neyi, nereden, hangi lisansla indirdiği [THIRD_PARTY.md](THIRD_PARTY.md) dosyasında.

## Lisans

[Apache License 2.0](LICENSE). Uygulama ücretsizdir: ücretli sürümü, reklamı, kilitli özelliği yok. Destek olmak istersen [GitHub Sponsors](https://github.com/sponsors/cnrozkn) sayfası var.

BannerlordML bağımsız bir hayran projesidir; TaleWorlds Entertainment ya da Valve ile bağlantısı yoktur, onlar tarafından onaylanmamıştır. Mount & Blade ve Bannerlord, TaleWorlds Entertainment'ın ticari markalarıdır. Oyunun kendi kopyan olmalı.
