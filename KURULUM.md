# AgentHQ’yu Mac’e kurma

**[Mac uygulamasını indir](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip)** · [Sürüm notları ve doğrulama dosyası](https://github.com/atahanhaznedar/AgentHQ/releases/latest) · [English](README.md)

## İlk kullanım

1. Apple Silicon işlemcili ve macOS 13 veya üstü bir Mac kullan. AgentHQ’nun güncel sürümü Intel Mac’ler için derlenmedi. Codex’in kendi sistem gereksinimleri farklı olabilir.
2. [OpenAI’ın masaüstü kurulum rehberini](https://developers.openai.com/codex/app/) izleyerek giriş yap ve bu Mac’te bir Codex görevi başlat. Zaten kullanıyorsan bu adımı atlayabilirsin.
3. İndirdiğin `AgentHQ-Mac-arm64.zip` dosyasını aç. `AgentHQ.app` dosyasını Uygulamalar klasörüne taşı ve çift tıkla. Uygulama yerel olarak imzalandı. Apple Developer ID imzası ve Apple noter onayı yok. macOS uygulamayı engellerse [Apple’ın güvenli açma kılavuzunu](https://support.apple.com/tr-tr/102445) incele. Kaynağından emin olmadığın dosyayı çalıştırma.
4. Üst menü çubuğundaki robotu tıkla. **Open dashboard** ile ofisi aç. Pencereyi kapatırsan menüdeki takip devam eder.

AgentHQ, Codex’i kurmaz veya senin adına oturum açmaz. Aynı macOS kullanıcı hesabındaki uyumlu Codex kayıtlarını salt okunur olarak kontrol eder. Ayrı API anahtarı gerekmez. Bir başkasının Codex klasörünü veya hesap dosyalarını kopyalama.

## 1.8 sürümünde proje katları

Codex’teki her yerel proje için ayrı bir kat var. **Project floors** listesinden veya ofisin üstündeki kat adına tıklayarak kat değiştir. Herhangi bir projeye bağlı olmayan ya da hangi projeye ait olduğu belirlenemeyen konuşmalar en üstteki **Others** katında görünür.

- **Manage** ile panoda, aramada ve sayaçlarda hangi projelerin görüneceğini seç. **Save changes** seçimini Mac’inde saklar. Gizlediğin projeler Codex’te çalışmaya devam eder ve menü çubuğundaki sayıya dahildir.
- **Start work** seçtiğin proje klasöründe boş bir Codex sohbeti açar. Birden fazla klasör varsa birini seç. Mesajı sen gönderirsin. Codex etkinliği kaydettiğinde ajan katta görünür. **No folder** yazıyorsa Codex’te proje klasörünü kontrol et. **Others** katında **New chat** doğrudan boş bir sohbet açar.
- **Agents** ile o kattaki arşivlenmemiş eski sohbetleri ve alt ajanları da bulabilirsin. Ofiste son etkinlikler görünür. Kalabalık ekipler birden çok odaya ayrılır. Yeşil noktanın yanındaki 4/8, son sekiz ajandan dördünün çalıştığını gösterir.

AgentHQ yeni sohbeti proje klasöründe başlatır ve kat bilgisini bu Mac’te tutar. Codex’in proje ayarlarını değiştirmediği için sohbet, Codex’in kendi kenar çubuğunda farklı bir yerde görünebilir.

## Ofiste dolaşma ve ajanları ziyaret etme

Altın yıldızlı yönetici sensin. Ajan sayısına dahil edilmezsin. Ofisin altından **You** seçeneğini aç ve karakterini seç. Tercihin bu Mac’te kaydedilir.

1. **1.7.1** sürümünde yürümek için **← ↑ ↓ →** tuşlarını basılı tut, durmak için bırak. Noktalı yolların kesiştiği yerlerde dönebilirsin. Animasyon kapalıysa her basışta bir adım atarsın. Arama kutusundan çıkmak için **Esc** tuşuna bas.
2. Bir ajana yaklaşınca çevresi aydınlanır ve **Chat with** düğmesinde adı görünür. **Enter** tuşuna bas veya düğmeye tıkla. O ajanın Codex sohbeti açılır. Yanından geçerken sohbet açılmaz. Mesajı yalnızca sen gönderirsin.

Fareyle de dolaşabilirsin.

1. **Paths** ile koridorları göster. İşaretli yola tıkladığında karakterin oraya yürür. Dört ortamda da rotalar mobilyaların çevresinden geçer.
2. **Visit & chat** düğmesine, ardından bir ajana tıkla. Ajan kartındaki **Walk over & chat** de aynı işi yapar. Masasına ulaştığında sohbet açılır. Ziyareti **Esc** ile iptal edebilir veya bir yön tuşuyla kontrolü devralabilirsin. Hareket kapalıysa yürüyüş atlanır.
3. Kahve makinesine veya **Café** düğmesine tıkla. Kendini ya da bir ajanı seç. **Espresso** ile çekirdekler öğütülür, kahve demlenir ve süt köpürtülür. **Granola** ile kahvaltı molası başlar. Bu animasyonlar gerçek Codex görevlerini durdurmaz.

![AgentHQ’da kahve molası](Docs/barista.png)

## Ajanlar sana geldiğinde

Bir ajan soru sorduğunda, izin istediğinde veya görevi başarısız olduğunda yanına gelir. Yanıtını beklerken yürürsen seni takip eder. **Enter** ile sohbeti açmak veya taslak yazmak ajanı masasına göndermez. AgentHQ Chat’te her soru için bir seçenek işaretle veya kendi yanıtını yaz. **Send answer** yanıtını AgentHQ’da başlattığın göreve hemen iletir. Görevi başka bir uygulama yürütüyorsa **Queue answer** yanıtı aynı sohbetin sonraki turuna ekler. Bu işlem, mevcut turda bekleyen bir onayı veya zorunlu soruyu çözmez. Böyle bir isteği görevi başlattığın uygulamada yanıtla. Yanıtın kaydedilince ajan masasına döner ve Codex’teki çalışma durumunu gösterir. Başarısız görev bildirimlerini veya isteğe bağlı takip sorularını **×** ile kapatabilirsin. AgentHQ senin yerine mesaj göndermez veya izin vermez.

Diğer katlardaki sorular **?** ile işaretlenir. Hareket kapalıysa ayrıntılar için ajana tıkla. Soru işaretiyle biten bir son mesaj da ziyareti tetikleyebilir. Pano açıkken uygulama, etkin ana oturumun yerel kaydının son 1 MiB’ında soru ve yanıtları denetler. Daha eski veya kaydedilmemiş sorular gözden kaçabilir.

## Ajanla konuşma

**AgentHQ 1.6** ile sohbet ana uygulamaya eklendi. 1.5 kullanıyorsan robot menüsünden **Check for Updates**, ardından **Update & Restart** seç. Ofis tercihlerin korunur. Ayrı Talk önizlemesini kullandıysan onu kapatıp ana uygulamada **Chat** düğmesini kullan. Dil ve kısayol tercihlerini ana uygulamada ayarlayabilirsin. Uygulamadan çıkmadan veya güncellemeden önce devam eden işleri bitir ve taslaklarını kaydet.

1. Menü çubuğundan **Chat**, ajan ayrıntılarından **Open chat** seç veya panelde **⌘J** tuşlarına bas. **⌘N** ile doğrudan yazmaya başla. İlk mesajı **⌘Return** ile gönderdiğinde Codex sohbeti salt okunur olarak başlatır. Dosyalar üzerinde çalışmak için göndermeden önce **Add folder** ile klasör ekleyebilirsin.
2. Mesajını yaz veya mikrofonu basılı tut. macOS ilk kullanımda mikrofon ve konuşma tanıma izni isteyebilir. İzin verdikten sonra tekrar basılı tut. Taslağını kontrol et ve **Send** ile gönder. Bu işlem mevcut Codex hesabının kullanım sınırlarına tabidir ve gerçek bir işlem başlatabilir.
3. Ayarlardan Türkçe veya İngilizceyi, sesli yanıtı ve basılı tutarak konuşma kısayolunu seçebilirsin. Cihazda tanıma yoksa Apple üzerinden çevrimiçi tanımaya ayrıca izin vermen gerekir. Bu durumda ses Apple’a gönderilebilir.
4. AgentHQ’nun yönettiği iş sürerken **Steer** ile ek talimat yollayabilir, **Stop task** ile durdurabilirsin. Başka bir uygulamada çalışan ajana **Queue message** ile mesaj bırakabilirsin. Codex mesajı mevcut turdan sonra işler. Codex boşta olan sohbeti hâlâ kilitli tutuyorsa **Continue in new chat** ile geçmişi ve taslağını ayrı, salt okunur bir sohbete taşıyabilirsin. Göndermeden önce taslağı kontrol et. Alt ajanlarda **Message lead** ile ana sohbet için bir taslak oluşturabilirsin. Mesajı sen gönderirsin.

## Hangi sayı ne anlama geliyor?

- **…** İlk okuma sürüyor.
- **–** Kayıtlar henüz yok, okunamıyor veya biçimi uyumsuz. Menüden **Setup guide** ile resmi rehberi açabilirsin. Bir görev başlatınca AgentHQ iki saniye arayla tekrar dener.
- **0** Kayıtlara erişildi. Şu an sayılan aktif ajan yok.
- **↑** AgentHQ güncellemesi var.

Yalnızca bulutta bulunan görevler veya farklı bir yerel kayıt biçimi kullanan sürümler görünmeyebilir. Ajan sayısı tahminidir. Birden çok kişinin paylaştığı macOS hesabındaki kayıtlar birbirinden ayrılmaz. Ekran paylaşırken görev başlıklarına ve ilerleme mesajlarına dikkat et.

## Çalışma ortamını değiştirme

Dişli simgesinden veya **⌘,** kısayoluyla **Settings → Office design** bölümünü aç. Menü çubuğundaki dişli simgesinden de **Office Settings** seçeneğine ulaşabilirsin. **Codex Office**, **Nordic Office**, **Kyoto Garden** ve **Orbit Station** arasından bir önizleme seç. Tercihin bu Mac’te kaydedilir. Ajanlar, filtreler ve yakınlaştırma aynı kalır. Güneş veya ay menüsünden otomatik ışığı seçersen tüm ortamlar yerel saatle 07.00’de gündüze, 19.00’da geceye geçer.

![AgentHQ ortam seçimi](Docs/workspaces.png)

## Güncelleme ve başlangıç

AgentHQ 1.4 ve sonrası açılışta ve çalışırken günde bir kez GitHub Releases’i kontrol eder. Bu isteğe Codex kayıtları eklenmez. GitHub normal bağlantı bilgilerini görebilir. Robot menüsündeki dişli simgesinden günlük kontrolü kapatabilir veya **Check for Updates** ile elle kontrol edebilirsin.

**1.5 ve sonrasında** ↑ göründüğünde robot menüsünden **Update & Restart** seç. AgentHQ imzalı sürüm bilgisini doğrular, paketi indirir, imzasını kontrol eder ve güncellemeyi kurup menü çubuğunda yeniden açılır. Codex görevleri çalışmaya devam eder. macOS yazma izni isteyebilir. Günlük kontrol kendiliğinden kurulum başlatmaz.

İndirme yarıda kaldıysa **Retry & Restart** ile tekrar dene. Sürüm değiştiyse yeniden kontrol et. İmza doğrulanamıyorsa mevcut kopyayı kullanmaya devam et ve dişli menüsünden sürüm notlarına bak.

**1.4 veya daha eski sürümdeysen** [güncel ZIP’i](https://github.com/atahanhaznedar/AgentHQ/releases/latest/download/AgentHQ-Mac-arm64.zip) bir kez elle indir. Robot menüsünden **Quit** seç. ZIP’i açıp eski uygulamayı aynı klasörde yenisiyle değiştir ve tekrar aç.

Oturum açınca başlaması için Sistem Ayarları → Genel → Giriş Öğeleri bölümünde AgentHQ’yu ekle. Bu tercih her Mac’te ayrı yapılır. Kaldırmak için giriş öğesini sil, menüden **Quit** seç ve uygulamayı Çöp Sepeti’ne taşı. Codex kayıtlarına dokunman gerekmez.
