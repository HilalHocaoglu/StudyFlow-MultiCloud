# StudyFlow: çoklu bulut proje planı

## Kısa özet

StudyFlow, ders görevlerini kaydeden ve görevlere özel not dosyası yükleyen küçük bir çalışma planlayıcısıdır. Arayüz Azure'da, API ve veri katmanı AWS'de çalışır. Kullanıcı Microsoft Entra ID ile oturum açar; API, Entra access token'ını doğrular. Özel S3 deposuna gelen dosya yüklemesi bir Lambda olayını tetikler. Google Analytics 4, arayüzdeki özel olayları ve dosya işleme tamamlandığında sunucu olayını kaydeder.

**Maliyet kapısı:** Azure ve AWS hesaplarında 5 USD aylık bütçe uyarısı görülmeden uygulama kaynakları oluşturulmayacak. Uyarılar harcamayı durdurmaz; yalnızca bildirir. Dağıtım öncesi ve sonrası gerçek maliyet portal ekran görüntüleriyle kontrol edilecek.

## Mimari

```mermaid
flowchart LR
    U[Öğrenci tarayıcısı]
    E[Microsoft Entra ID]
    AZ[Azure Blob Static Website<br/>React arayüz]
    GW[AWS API Gateway HTTP API<br/>Entra JWT authorizer]
    API[AWS Lambda API]
    DB[(Amazon DynamoDB)]
    S3[(Özel Amazon S3 bucket)]
    EVT[AWS Lambda olay işleyicisi<br/>S3 ObjectCreated]
    SM[AWS Systems Manager Parameter Store<br/>SecureString]
    GA[Google Analytics 4]

    U -->|Arayüzü yükle| AZ
    U -->|Giriş / access token| E
    U -->|Bearer token + görev isteği| GW
    GW -->|JWT doğrulanmış istek| API
    API --> DB
    API -->|Kısa ömürlü imzalı yükleme| U
    U -->|Dosyayı doğrudan yükle| S3
    S3 -->|ObjectCreated olayı| EVT
    EVT --> DB
    EVT -->|SecureString'i rol ile al| SM
    EVT -->|note_processed özel olayı| GA
    U -->|task_created / note_uploaded| GA
```

| Sağlayıcı | Bileşen | Neden burada? |
|---|---|---|
| Azure | Blob Storage static website | Sunucu çalıştırmadan statik arayüz sunar; site içeriği küçük ve istek oldukça ücretlenir. |
| Microsoft | Entra ID app registration | Kullanıcının istediği Microsoft ile giriş ve token üretimi. |
| AWS | API Gateway HTTP API + Lambda | İstek başına çalışan, boşta sunucu ücreti oluşturmayan korumalı API. |
| AWS | DynamoDB | Kalıcı görev kayıtları; sunucusuz ve küçük veri hacmi. |
| AWS | Özel S3 bucket + olay Lambda'sı | Dosyaları gizli tutar; yükleme olayı otomatik işleme başlatır. |
| AWS | Systems Manager Parameter Store (`SecureString`, Standard) | GA4 Measurement Protocol API secret'ını kod ve düz uygulama ayarlarından ayrı saklar. Lambda değeri yalnızca IAM rolüyle okur; sabit aylık secret ücretinden kaçınır. |
| Google | GA4 | Arayüz özel olaylarını ve dosya işleme olayını raporlar. |

Azure'da sunulan tarayıcı arayüzü AWS API'sine HTTPS çağrısı yapar. Böylece iki bulut yalnızca aynı projede bulunmaz; Azure'daki ön yüz AWS'deki API'yi fiilen kullanır. Dosya verisi uygulama tarafından herkese açık yapılmaz. Static website dosyaları herkese açık olsa da görev ve dosya verileri API kimlik doğrulamasının ve özel S3 erişiminin arkasında kalır.

## Partlar ve geçiş ölçütleri

Her part kendi ölçütleri geçmeden sonraki partın uygulama kaynaklarına başlanmayacak.

### Part 0 — hesaplar ve maliyet koruması

- Azure aboneliğinde ve AWS hesabında aylık 5 USD uyarı bütçesi oluştur.
- Uyarıların uygulama kaynaklarından önce oluştuğunu portalda doğrula.
- AWS hesabının erişilebilir olduğunu, Azure aboneliğinde maliyet bütçesi yönetme izni bulunduğunu doğrula.

**Geçiş testi:** İki sağlayıcının bütçe listesinde doğru kapsam ve 5 USD eşik görülür. Azure portalında yalnızca faturalama hesabı görünürse bu part geçmez; abonelik kapsamı/rolü çözülür.

**Şu anki durum (2026-12-04):** Azure Budgets ekranında bütçe listesi boş. AWS hesabı 5 USD aylık `studyflow-monthly-guardrail` bütçesini zaten içeriyor; portalda gerçek %85/%100 ve tahmin %100 uyarıları ile doğrulanmış alıcı görüldü. AWS Free Plan ekranı 120 USD kredi, 2027-03-25'e kadar 112 gün ve bu ay 0 USD maliyet gösteriyor. AWS bütçesi Terraform'a import edilecek; Azure 5 USD bütçesi Terraform bootstrap tarafından oluşturulacak. AWS bildiriminde daha önce onaylanan hesap iletişim e-postası, Azure'da abonelikteki Owner rolü kullanılacak. **Azure uyarısı oluşturulup portalda doğrulanana kadar uygulama kaynakları oluşturulmayacak. Bütçeler harcamayı kesmez; ücretsiz plan/kredi koşulları ve toplam maliyet her apply öncesi yeniden kontrol edilecek.**

**Sözlü sınav kartları**

1. **EN:** Why do we create budgets before deploying the app?  
   **TR:** Uygulamayı dağıtmadan önce neden bütçe oluşturuyoruz?  
   **Cevap:** Sürpriz maliyeti erken fark etmek için. Bütçe uyarısı harcamayı kesmez; kaynakları yine sınırlayıp gerektiğinde sileriz.
2. **EN:** Does a budget alert stop cloud resources automatically?  
   **TR:** Bütçe uyarısı bulut kaynaklarını otomatik durdurur mu?  
   **Cevap:** Hayır. Harcama eşiği aşılınca bildirim verir; durdurmayı biz yaparız.

### Part 1 — Terraform, uzak state ve OIDC

- `infra/bootstrap` önce iki bütçeyi, şifreli/private S3 state bucket'ını, Azure statik site/Entra kayıtlarını ve OIDC rollerini Terraform ile kurar; ilk bootstrap state'i bucket oluşunca S3'e taşınır.
- `infra/terraform` yalnızca AWS API, DynamoDB, S3, Lambda ve SSM kaynaklarını yönetir. Azure deploy OIDC yetkisi yalnızca statik site Storage hesabına yazabilir; AWS PR plan rolü salt okunur ve GitHub'ın onaylı `terraform-plan` environment'ını ister.
- Terraform planında yalnızca beklenen kaynakları göster; kodda erişim anahtarı, client secret veya GA4 API secret bulunmasın.

**Geçiş testi:** `terraform fmt -check`, her iki stack için `terraform validate`, plan incelemesi ve gizli değer taraması başarılı. State uzak backend'den okunuyor; rol güven politikaları GitHub OIDC subject'ini ve ayrı plan/deploy izinlerini sınırlıyor.

**Sözlü sınav kartları**

1. **EN:** Why do we use Terraform remote state?  
   **TR:** Terraform uzak state'i neden kullanıyoruz?  
   **Cevap:** Ekip ve CI aynı kaynak durumunu paylaşsın, değişiklikler kilitlensin ve yerel bilgisayara bağlı kalmasın diye.
2. **EN:** Why use GitHub OIDC instead of long-lived cloud keys?  
   **TR:** Kalıcı bulut anahtarları yerine GitHub OIDC neden kullanıyoruz?  
   **Cevap:** GitHub kısa ömürlü kimlik alır; repoda döndürülebilir bir AWS/Azure anahtarı tutmamız gerekmez.
3. **EN:** Why does bootstrap start with local state before switching to S3?<br>
   **TR:** Bootstrap neden S3'e geçmeden önce yerel state ile başlar?<br>
   **Cevap:** S3 bucket henüz yokken uzak state başlatılamaz. Terraform önce bütçeleri ve bucket'ı kurar; sonra yerel state aynı kaynakları koruyarak S3'e taşınır.

### Part 2 — Entra kimliği ve görev API'si

- Entra API ve SPA uygulama kayıtları `infra/bootstrap` tarafından Terraform ile kurulur; API için `access_as_user` delegated scope'u tanımlanır.
- API Gateway JWT authorizer'ı Entra issuer, API audience ve scope ile yapılandır.
- Görevleri listeleme, ekleme, tamamlama ve silme işlemlerini AWS Lambda'da uygula. DynamoDB partition key'ini Entra `tid` ve `oid` claim'lerinden türet.

**Geçiş testi:** Token olmadan, yanlış audience ile veya yanlış issuer ile istekler `401` alır. Geçerli kullanıcı görev oluşturup okuyabilir; kayıt başka kullanıcının partition'ına yazılmaz.

**Sözlü sınav kartları**

1. **EN:** Where is the Entra token validated?  
   **TR:** Entra token'ı nerede doğrulanıyor?  
   **Cevap:** API Gateway JWT authorizer'da. Issuer, audience, süre ve imzayı kontrol eder; Lambda doğrulanmış claim'leri alır.
2. **EN:** How do we keep one student's tasks separate from another's?  
   **TR:** Bir öğrencinin görevlerini diğerinden nasıl ayırıyoruz?  
   **Cevap:** DynamoDB partition key'ini doğrulanmış Entra tenant ve kullanıcı kimliğinden üretip her sorguda kullanıyoruz.

### Part 3 — özel dosya deposu ve olay işleme

- Public access'i kapalı, şifreli S3 bucket oluştur.
- API yalnızca görevin sahibi için kısa süreli, boyut sınırı olan upload formu üretir.
- S3 `ObjectCreated` olayı ayrı Lambda'yı çalıştırır; dosya metadata'sını DynamoDB'ye yazar ve GA4'e `note_processed` olayı gönderir.

**Geçiş testi:** Dosya yüklemesinden sonra event Lambda çalışır, metadata göreve bağlanır ve S3'te anonim `GetObject` başarısız olur. Boyut sınırı üzerindeki yükleme reddedilir.

**Sözlü sınav kartları**

1. **EN:** Why trigger a Lambda from an S3 event?  
   **TR:** Lambda'yı neden S3 olayıyla tetikliyoruz?  
   **Cevap:** Dosya geldikten sonra işlemeyi istek yaşam döngüsünden ayırıp otomatik başlatmak için.
2. **EN:** How is the uploaded file kept private?  
   **TR:** Yüklenen dosya nasıl özel tutuluyor?  
   **Cevap:** Bucket public access block ile kapalı; tarayıcı yalnızca API'nin kısa süre için imzaladığı yüklemeyi yapabiliyor.

### Part 4 — Azure arayüzü ve GA4

- Azure static website'te Türkçe React arayüzü sun.
- MSAL ile Entra girişini ve korumalı API çağrılarını bağla.
- `task_created` ve `note_uploaded` özel GA4 olaylarını arayüzden gönder; GA4 API secret'ını yalnızca AWS Systems Manager Parameter Store `SecureString` içinden olay Lambda'sına ver.

**Geçiş testi:** Gerçek tarayıcıda Microsoft ile giriş, görev ekleme ve dosya yükleme çalışır; GA4 Realtime'da özel olaylar görünür. Uygulama loglarında secret bulunmaz.

**Sözlü sınav kartları**

1. **EN:** Why can a static Azure site call an AWS API?  
   **TR:** Azure'daki statik site AWS API'sini neden çağırabiliyor?  
   **Cevap:** Tarayıcı HTTPS ile istek gönderir; API CORS'u Azure origin'ine açar ve Entra access token'ını ayrıca doğrular.
2. **EN:** Which GA4 event proves the upload flow?  
   **TR:** Yükleme akışını hangi GA4 olayı kanıtlıyor?  
   **Cevap:** Arayüz `note_uploaded`, S3 olayından sonra sunucu Lambda'sı `note_processed` gönderir.

### Part 5 — GitHub Actions CI/CD

- Pull request'te uygulama kontrolleri, Terraform biçim/doğrulama ve Terraform planı çalıştır. AWS plan rolüne erişim, onaylı `terraform-plan` GitHub Environment'ı üzerinden verilir; fork PR'ları yalnızca güvenli kontrolleri çalıştırır.
- `main` branch'ine birleşmede OIDC ile Terraform apply ve Azure static site yayını yap.
- AWS plan rolü salt okunur; AWS deploy rolü ile Azure site yükleme OIDC'si yalnızca `main` subject'ine bağlıdır. GA4 API secret GitHub Secret'tan SSM `SecureString`'e ephemeral/write-only Terraform değeriyle aktarılır.

**Geçiş testi:** Bir PR run plan üretir; main'e merge başarılı dağıtım yapar. GitHub loglarında cloud access key görünmez; GA4 API secret yalnızca Parameter Store `SecureString` kaynağına yazılır.

**Sözlü sınav kartları**

1. **EN:** What runs on a pull request and what runs after merge?  
   **TR:** Pull request'te ve merge sonrasında ne çalışıyor?  
   **Cevap:** PR kontroller ve Terraform planı çalıştırır; main'e merge apply ve statik site dağıtımını başlatır.
2. **EN:** Why separate the plan and deploy roles?  
   **TR:** Plan ve deploy rollerini neden ayırıyoruz?  
   **Cevap:** PR'ın yalnızca okuma/plan yetkisi olsun; kaynak oluşturma yetkisi korunan main dağıtımında kullanılsın.

### Part 6 — README, demo ve kapatma

- README'ye çalışan mimari diyagramı, bulut seçimi, deploy adımları, kaynaklı maliyet tahmini, gerçek maliyet ekran görüntüsü, el ile yapılan işlemler ve her ekip üyesinin katkısını ekle.
- 10 dakikayı aşmayan videoda giriş, veri tabanı özelliği, dosya olayı, GA4 Realtime, Terraform plan/deploy ve Parameter Store'daki gizli değeri göster.
- Ekran kaydından sonra uygulama state'inde `terraform destroy` çalıştır; bütçe uyarıları ve remote state'i koru. Gerçek faturayı ve kalan kaynakları tekrar kontrol et.

**Geçiş testi:** Video 10 dakikadan kısa, bağlantı açılıyor, README'deki her zorunlu ölçüt görülebilir ve kaynaklar silinmiş durumda.

**Sözlü sınav kartları**

1. **EN:** Why do we destroy the environment after recording?  
   **TR:** Kayıttan sonra ortamı neden siliyoruz?  
   **Cevap:** Kullanılmayan kaynakların ücret biriktirmesini önlemek için; bütçe ve state gibi koruyucu kaynakları ayrı tutarız.
2. **EN:** What proves the cost estimate is real?  
   **TR:** Maliyet tahmininin gerçeğe dayandığını ne kanıtlar?  
   **Cevap:** Dağıtım döneminden sonra Azure ve AWS Cost Management ekranlarından alınmış, tarih ve kapsamı görünen gerçek maliyet görüntüleri.

## Maliyet varsayımı ve riskler

- Küçük sınıf demosu, kısa süreli dağıtım, az sayıda küçük dosya ve düşük istek hacmi hedeflenir. Tahmini toplam aylık harcama 5 USD altında tutulacak; bu bir garanti değildir.
- Azure Blob static website barındırma özelliğinin kendisi ücretsizdir; depolama ve istekler ücretlenebilir. Azure Storage static website kimlik doğrulaması sağlamaz; kullanıcı verisi buraya yazılmaz.
- S3, Lambda, HTTP API ve DynamoDB küçük hacimde ve mümkün olduğunca ücretsiz kapsamda tutulacak. Parameter Store Standard parametresinin depolama ücreti yoktur; `SecureString` çözme işlemleri KMS API isteği kullanır ve kullanım sayısına bağlı küçük ücret doğabilir. AWS kredisi/ücretsiz kapsamı ve portal maliyeti deploy öncesi doğrulanacak.
- AWS Free Tier/credit kapsamı hesap açılış tarihi ve planına göre değişir. Dağıtımdan önce hesapta geçerli ücretsiz kullanım kapsamı kontrol edilir; sınır aşımı ve ücretsiz sürenin bitmesi maliyet yaratabilir.
- AWS Budgets ve Azure bütçeleri alarmdır, harcama limiti değildir. S3 dosya boyutu ve API istek hızına sınır konacak; log saklama süresi kısa tutulacak.
- İlk Terraform bootstrap'ı remote state bucket'ını yaratmak için geçici olarak yerel state kullanabilir. Bucket yaratıldıktan sonra bootstrap state uzak S3 backend'e taşınacak; uygulama yığını yalnızca uzak state ile çalışacak. Yerel `.tfstate` dosyası repoya eklenmeyecek.

## El ile yapılması beklenen işlemler

1. Azure ve AWS hesaplarına erişim; bütçe kapsamı/izinleri; varsa öğrenci kredilerinin etkinliğini doğrulama.
2. GA4 property ve web data stream oluşturma; Measurement ID ve API secret'ı edinme. API secret yalnızca korumalı CI secret girişi üzerinden AWS Parameter Store `SecureString` kaynağına aktarılacak.
3. GitHub deposu oluşturma ve gerekiyorsa takım arkadaşlarının erişimini paylaşma.
4. Demo videosunu kullanıcı hesabına yükleme ve README'ye bağlantı ekleme.

Bu işlemler cloud platform hesaplarının ve Google Analytics arayüzünün kullanıcı sahipliğinde olmasından kaynaklanır. Proje kaynakları ve GitHub workflow'ları Terraform/Actions ile yönetilir.

## Resmî kaynaklar

- [Azure Storage static website](https://learn.microsoft.com/en-us/azure/storage/blobs/storage-blob-static-website)
- [Azure Cost Management budget alerts](https://learn.microsoft.com/en-us/azure/cost-management-billing/costs/cost-mgt-alerts-monitor-usage-spending)
- [AWS Free Tier](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier.html)
- [AWS Budgets pricing](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/)
- [Amazon API Gateway pricing](https://aws.amazon.com/api-gateway/pricing/)
- [DynamoDB pricing and free tier](https://aws.amazon.com/dynamodb/pricing/)
- [API Gateway JWT authorizers](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html)
- [GA4 custom events](https://developers.google.com/analytics/devguides/collection/ga4/events)
