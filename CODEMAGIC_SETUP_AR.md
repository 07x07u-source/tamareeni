# بناء تماريني للآيفون من Windows

هذا مشروع Flutter لنسخة ياسر. يبني المسار ملف iPhone فعليًا غير موقّع. لا ينشره ولا يحتاج بيانات حساب Apple في السحابة. يلزم اتصال بالإنترنت لأول دخول بحساب تماريني المصرّح له.

## ١. المستودع الخاص

المستودع الخاص هو [07x07u-source/tamareeni](https://github.com/07x07u-source/tamareeni) والفرع المعتمد هو `main`. افتحه بالحساب المصرّح له وتحقق من علامة القفل ووجود `codemagic.yaml` بجانب `pubspec.yaml` في الجذر. انتقل مباشرة إلى الخطوة الثانية لأول بناء.

للتحديثات القادمة استخدم مجلد المشروع المرتبط بالمستودع. عند العمل من جهاز آخر انسخ المستودع بواسطة `git clone https://github.com/07x07u-source/tamareeni.git`. راجع الملفات قبل أي رفع.

```powershell
git status --short
git check-ignore config/client.local.json android/key.properties ios/Flutter/Generated.xcconfig
git ls-files ios/Runner/Info.plist ios/Runner.xcodeproj/project.pbxproj ios/Podfile codemagic.yaml pubspec.lock
git diff --cached --name-only
```

أضف التغييرات المقصودة فقط، وراجعها قبل الالتزام ثم ارفعها باستخدام `git push origin main`. لا ترفع مجلد التسليم أو ملف إعداد الحساب أو مفاتيح التوقيع أو أي نسخة من بياناتك. حافظ على خصوصية المستودع.

## ٢. ربط Codemagic

1. افتح [Codemagic](https://codemagic.io/) وأنشئ حسابًا أو ادخل باستخدام GitHub. من Applications اختر Add application ثم GitHub.
2. اختر Next ثم Authorize integration عند الحاجة. ثبّت تطبيق Codemagic CI/CD على الحساب الصحيح وحدد **Only select repositories** واختر مستودع تماريني وحده. [تعليمات الربط الرسمية](https://docs.codemagic.io/getting-started/adding-apps/).
3. اختر المستودع ثم Flutter إن ظهر سؤال التقنية. أكمل إضافة التطبيق. اختر إعدادات `codemagic.yaml` من المستودع وافحص الفرع main عبر Check for configuration file أو تبويب البناء من YAML. لا تضف إعداد توقيع iOS أو نشر.
4. من إعدادات التطبيق اختر Environment variables. أنشئ مجموعة اسمها بالضبط `tamareeni_client` وأضف القيم الثلاث التالية، كل قيمة في حقل منفصل. اختر Secret لمنع ظهورها في السجل. احصر صلاحية المجموعة في التطبيق والفرع الموثوق. [توثيق المجموعات](https://docs.codemagic.io/yaml-basic-configuration/yaml-getting-started/).

| الاسم | القيمة |
| --- | --- |
| `SUPABASE_URL` | عنوان المشروع الحالي بصيغة HTTPS دون شرطة مائلة في النهاية |
| `SUPABASE_PUBLISHABLE_KEY` | المفتاح العام الذي يبدأ بـ `sb_publishable_` |
| `TAMAREENI_OWNER_EMAIL` | بريد المالك المعتمد على الخادم بأحرف صغيرة |

القيم الفعلية موجودة على جهاز Windows في `work/tamareeni/config/client.local.json` داخل مساحة العمل الأصلية فقط. الملف الموجود بحزمة المصدر مثال غير عامل. لا ترفع الملف الفعلي ولا تُدخل كلمة مرور قاعدة البيانات أو مفتاح Resend أو `service_role` أو Apple ID. القيم الثلاث تُستخدم داخل العميل، وإخفاؤها في سجلات البناء لا يجعلها أسرارًا داخل الملف التنفيذي. تبقى سياسات الخادم وتحقق OTP أساس حماية الحساب. لا تتطلب هذه النسخة تعديل Supabase.

## ٣. تنفيذ البناء

1. اختر Start new build ثم main ثم **Tamareeni iOS - Sideloadly IPA**. المعرّف هو `ios-unsigned-sideloadly`. راجع رقم الالتزام وابدأ البناء يدويًا.
2. يعتمد المسار على Mac mini M2 وFlutter 3.47.2 و[Xcode 26.5](https://docs.codemagic.io/specs-macos/xcode-26-5/) وCocoaPods وNode 22. حُددت الإصدارات لمطابقة قفل التبعيات وإتاحة اختبارات مشغّل الوسائط. يجري تثبيت Pods وفق [إعداد Flutter للمشروع](https://docs.flutter.dev/tools/pubspec#enable-swift-package-manager-field). لا يختار المسار جهاز محاكاة.
3. تابع سجل كل خطوة. يُفحص إعداد العميل وتُستعاد الحزم مع قفل الإصدارات. يُولَّد ملف Drift فقط. لا توجد تعليقات توليد Riverpod، وملف التغذية مصدر مستقل. ثم يُشغّل `pod install` والتحليل والاختبارات. ينفذ أمر الإصدار التالي بعد نجاحها.

```sh
flutter build ios --release --no-codesign --no-pub --dart-define-from-file=config/client.local.json
```

4. يتوقع البرنامج `build/ios/iphoneos/Runner.app`، ويفحص معرّف الحزمة والإصدار والمنصة الفعلية عبر lipo وvtool. ينسخ التطبيق بواسطة ditto إلى Payload ثم يحزمه من المجلد الأب. يفحص كل ملف والأذونات والروابط والأصول ومحتوى الأرشيف. لا ينقل IPA إلى مجلد التسليم إذا فشل التحقق.
5. عند نجاح البناء افتح Artifacts وحمّل `Tamareeni-3.0.0-iOS-Unsigned.ipa` و`Tamareeni-3.0.0-iOS-Unsigned.ipa.sha256` و`verification.json` في مجلد واحد. ملف Podfile.lock الناتج متاح أيضًا لمراجعة التبعيات الأصلية وتثبيتها في البناء التالي. إذا نزّلت حزمة Artifacts مضغوطة ففك الحزمة الخارجية فقط.
6. قارن البصمة من PowerShell قبل التثبيت.

```powershell
$ipa = 'Tamareeni-3.0.0-iOS-Unsigned.ipa'
$expected = ((Get-Content "$ipa.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash -LiteralPath $ipa -Algorithm SHA256).Hash -ne $expected) { throw 'SHA-256 mismatch' }
```

بعد المطابقة اتبع [دليل Sideloadly](SIDELOADLY_INSTALL_AR.md). لا تشارك IPA علنًا.

## معالجة الأخطاء

| المشكلة | الإجراء |
| --- | --- |
| لا يظهر المستودع أو المسار | راجع صلاحية تطبيق GitHub، واسم الفرع ومكان YAML. أعد البحث عن ملف الإعداد بعد الدفع. |
| مجموعة مفقودة أو فشل client_config | تحقق من الأسماء الثلاثة واسم المجموعة ومن أن القيم ليست أمثلة. لا تطبع القيم في السجل. |
| إصدار بناء غير متاح | راجع [سياسة صور البناء](https://docs.codemagic.io/specs/xcode-update-policy/) وحدد صورة مستقرة متاحة للـ M2. لا تخفض SDK عن شرط ملف القفل. |
| فشل pub أو Drift | تحقق من Flutter وملف القفل وتوافق Dart. عالج أول خطأ، وأعد التوليد محليًا في بيئة مطابقة عند تعديل الجداول. |
| خطأ Pods أو Generated.xcconfig | تحقق من نجاح pub get وprecache، ووجود Podfile وهدف 15.0. عند خطأ فهرس قديم جرّب pod install --repo-update من مجلد ios على macOS. |
| خطأ Swift أو اختبار | افتح أول خطأ حقيقي في سجل الخطوة وحدد الملف والسطر. لا تتجاوز الاختبار أو تستخدم مسار النشر الموقّع. |
| طلب فريق أو شهادة | افحص اختيار مسار YAML الصحيح ووجود --no-codesign وعدم إضافة قدرات أو توقيع تلقائي. |
| فشل فحص IPA أو البصمة | افحص سجل vtool وInfo.plist والأصول واسم Runner. أعد التنزيل عند تلف البصمة. لا تستخدم ناتج iphonesimulator ولا تعدّل الامتداد. |

أول بناء macOS واختبار آيفون فعلي مطلوبان لإثبات التشغيل. نجاح التحليل على Windows لا يختبر ربط Swift والمكتبات الأصلية.
