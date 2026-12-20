# AgentHQ’yu Mac’e kurma

**[Mac uygulamasını indir](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip)** · [Sürüm notları ve doğrulama dosyası](https://github.com/atahanhaznedar/AgentHQ/releases/latest) · [English](README.md)

## İlk kullanım

1. Apple Silicon işlemcili ve macOS 13 veya üstü bir Mac kullan. AgentHQ’nun güncel sürümü Intel Mac’ler için derlenmedi. Codex’in kendi sistem gereksinimleri farklı olabilir.
2. [OpenAI’ın masaüstü kurulum rehberini](https://developers.openai.com/codex/app/) izleyerek giriş yap ve bu Mac’te bir Codex görevi başlat. Zaten kullanıyorsan bu adımı atlayabilirsin.
3. İndirdiğin `AgentHQ-Mac-arm64.zip` dosyasını aç. `AgentHQ.app` dosyasını Uygulamalar klasörüne taşı ve çift tıkla. Uygulama yerel olarak imzalandı. Apple Developer ID imzası ve Apple noter onayı yok. macOS uygulamayı engellerse [Apple’ın güvenli açma kılavuzunu](https://support.apple.com/tr-tr/102445) incele. Kaynağından emin olmadığın dosyayı çalıştırma.
4. Üst menü çubuğundaki robotu tıkla. **Open dashboard** ile ofisi aç. Pencereyi kapatırsan menüdeki takip devam eder.

AgentHQ, Codex’i kurmaz veya senin adına oturum açmaz. Aynı macOS kullanıcı hesabındaki uyumlu Codex kayıtlarını salt okunur olarak kontrol eder. Ayrı API anahtarı gerekmez. Bir başkasının Codex klasörünü veya hesap dosyalarını kopyalama.

## Hangi sayı ne anlama geliyor?

- **…** İlk okuma sürüyor.
- **–** Kayıtlar henüz yok, okunamıyor veya biçimi uyumsuz. Menüden **Setup guide** ile resmi rehberi açabilirsin. Bir görev başlatınca AgentHQ iki saniye arayla tekrar dener.
- **0** Kayıtlara erişildi. Şu an sayılan aktif ajan yok.
- **↑** AgentHQ güncellemesi var.

Yalnızca bulutta bulunan görevler veya farklı bir yerel kayıt biçimi kullanan sürümler görünmeyebilir. Ajan sayısı tahminidir. Birden çok kişinin paylaştığı macOS hesabındaki kayıtlar birbirinden ayrılmaz. Ekran paylaşırken görev başlıklarına ve ilerleme mesajlarına dikkat et.

## Güncelleme ve başlangıç

AgentHQ 1.4 ve sonrası açılışta ve çalışırken günde bir kez GitHub Releases’i kontrol eder. Bu isteğe Codex kayıtları eklenmez. GitHub normal bağlantı bilgilerini görebilir. Robot menüsündeki dişli simgesinden günlük kontrolü kapatabilir veya **Check for Updates** ile elle kontrol edebilirsin.

Yeni sürüm varsa **Get v…** ile sürüm sayfasını aç. ZIP’i indir, AgentHQ menüsünden **Quit** seç ve eski uygulamayı aynı klasörde yenisiyle değiştir. Ardından yeniden aç. 1.3 veya daha eski bir sürüm kullanıyorsan ilk güncellemeyi elle yapmalısın.

Oturum açınca başlaması için Sistem Ayarları → Genel → Giriş Öğeleri bölümünde AgentHQ’yu ekle. Bu tercih her Mac’te ayrı yapılır. Kaldırmak için giriş öğesini sil, menüden **Quit** seç ve uygulamayı Çöp Sepeti’ne taşı. Codex kayıtlarına dokunman gerekmez.
