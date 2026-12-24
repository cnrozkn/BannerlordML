<img src="docs/icon.png" width="96" alt="">

# BannerlordML

**Mount & Blade II: Bannerlord'u Apple Silicon Mac'lerde oyna ve modla.**

Bannerlord'un Mac sürümü yok, Mac'teki Steam de onu kurmuyor. BannerlordML, Windows oyununun ihtiyaç duyduğu her şeyi hazırlar, oyunu Steam'e indirtir ve modlarını yönetir. Tek uygulama, tek Kur düğmesi.

[English](README.md)

![Kurulum](docs/setup.png)

> **Henüz yayımlanmadı.** Yazıldığı Mac'te çalışıyor. 65 GB'lık oyun indirmesi dahil baştan sona kurulumu temiz bir Mac'te henüz denemedik.

## Nasıl çalışır

1. Uygulamayı aç, **Kur**'a bas. Wine'ı ve oyunun DirectX'ini Metal'e çeviren grafik katmanını indirir, Windows Steam'ini kurar.
2. Açılan pencerede Steam'e gir. Uygulama parolanı hiç görmez.
3. Steam'de **Yükle**'ye bas. İndirmenin ilerlemesini uygulama gösterir.
4. Uygulama mod desteğini ekler ve oynamaya başlarsın.

İstediğin an kapatabilirsin, kaldığı yerden sürer.

## Modlar

![Mod listesi](docs/mods.png)

- **Steam Atölyesi** modları abone olunca kendiliğinden listeye gelir. **Nexus** modları için `.zip`, `.7z` ya da `.rar` dosyasını pencereye bırak.
- **Yükleme sırası** modların kendi yazdığı kurallardan çıkar. Sürükleyerek değiştirebilirsin; kurallar yine önceliklidir.
- **Uyarılar** eksik gereksinimleri, çakışmaları, eski oyun sürümü için yapılmış modları ve Mac'te çöktüğünü gördüğümüz modları gösterir.
- **Profiller** her sefer için ayrı mod takımı tutar.
- **Kayıtlar** her açılıştan önce yedeklenir; her kaydın modlarının açık olanlardan farkı görünür.
- **Çökmeler** oyunun günlüğünden okunur ve sorumlu görünen modun adı verilir.

## Gerekenler

- macOS 14 ya da üstü, Apple Silicon Mac
- Steam hesabında Bannerlord
- 85 GB boş yer

Yalnız tek bir kurulumda denendi: MacBook Air M4 (24 GB), macOS 27.2.1, Bannerlord v1.5.7.

## Performans

Bu MacBook Air'de, 1920×1080 ve %85 çözünürlük oranıyla ölçtüklerimiz: sefer haritasında yaklaşık 49, meydan savaşında 58, iki tarafta 160'ar askerli kuşatmada 42 FPS. Büyük kuşatmalarda sınır işlemci; en çok **Savaş Büyüklüğü**'nü düşürmek işe yarar.

## Bilinen sınırlar

- Çok oyunculu mod denenmedi. BattlEye hile koruması kullanıyor, çalışacağına güvenme.
- Bir Steam hesabı aynı anda iki yerde bağlı kalamaz: Skyrim gibi başka bir Steam üzerinden çalışan oyunları önce kapat.
- More Trait Info v1.3.1.1 oyunu açılışta çökertiyor.
- `.rar` arşivleri macOS'un kendi aracıyla açılıyor, bunu denemedik.

## Kaldırma

Kayıtlar dahil her şey tek klasörde: `~/Library/Application Support/BannerlordML`. Kayıtlarını saklamak istiyorsan önce onları kopyala, sonra bu klasörü ve uygulamayı sil. Kurulum Apple'ın Rosetta'sını da kurmuş olabilir; onu başka uygulamalar da kullanır.

## Kendin derlemek için

Xcode gerekiyor.

```bash
scripts/build-app.sh   # dist/BannerlordML.app oluşturur
swift test
```

- `Sources/BannerlordKit`: kurulum durumu, modlar, yükleme sırası, kayıtlar, çökme özeti. Arayüz kodu yok.
- `Sources/BannerlordApp`: SwiftUI uygulaması, Türkçe ve İngilizce.
- `Resources/setup.sh`: indirir ve kurar. Her arşiv sabit bir SHA-256 ile denetlenir; Steam kurucusu doğrudan Valve'dan gelir.
- `Resources/engine.sh`: Steam'i ve oyunu çalıştırır. Her çözümün nedeni kendi satırının yanında yazıyor.

Karşılaştığımız sorunların ve çözümlerinin tablosu [İngilizce README'de](README.md#building-it-yourself).

## Teşekkür

[Wine](https://www.winehq.org) ve [Sikarugir](https://github.com/Sikarugir-App) derlemeleri, [DXMT](https://github.com/3Shain/dxmt), [BUTR](https://github.com/BUTR) ekibinin mod araçları ve dinamik çözünürlük donmasını belgeleyen [bottled-bannerlord](https://github.com/allbutgold/bottled-bannerlord). Bunun kolay olabileceğini gösteren [SkyrimMT](https://github.com/HorrorPills/skyrimmt). Uygulamanın indirdiği parçalar ve lisansları [THIRD_PARTY.md](THIRD_PARTY.md) dosyasında.

## Lisans

[Apache License 2.0](LICENSE).

BannerlordML bağımsız bir hayran projesidir. TaleWorlds Entertainment ya da Valve ile bağlantısı yoktur, onaylarını taşımaz. Mount & Blade ve Bannerlord, TaleWorlds Entertainment'ın markalarıdır. Oyunun kendi kopyana sahip olman gerekir.
