# تماريني 2.8.0

نسخة ياسر المشتركة لـ Android وiPhone. يبدأ الأسبوع يوم الأحد مع بقاء حصص الإثنين والأربعاء والجمعة والسبت. يحافظ التحديث على مواعيد التدريب المحفوظة وملفات المستخدم. يشرح [دليل التمارين](MACHINE_PLAN_V2.md) الخطة والأجهزة. الوثائق السابقة التي تشير إلى Android وحده تصف إصدارات أقدم.

## iPhone

راجع [جاهزية بناء 2.8.0](CODEMAGIC_READINESS_AR.md) لمسار البناء واسم الملف وخطوات الربط.

- ابدأ من [إعداد GitHub وCodemagic](CODEMAGIC_SETUP_AR.md)، ثم [التثبيت من Windows](SIDELOADLY_INSTALL_AR.md).
- المعرّف في المشروع `com.yaser.tamareeni`، والهدف iOS 15 فأحدث. يخص المسار جهازًا فعليًا. لا يضم المستودع ملف توقيع أو IPA جاهزًا.
- راجع [تقرير التوافق](COMPATIBILITY_AR.md) و[التحقق](TEST_REPORT_AR.md) قبل الاعتماد على النسخة.

## التطوير

استخدم Flutter 3.47.2 وDart 3.13.2 مع Node 22 أو ما يتوافق معه لفحص مشغّل الوسائط. يتطلب بناء الإصدار إعداد `config/client.local.json` محليًا بحسب المثال المرفق أو توليده من متغيرات البيئة الثلاثة عبر `python tool/client_config.py`. تحتوي حزمة المصدر على المثال فقط. لا تُشغّل التطبيق المنتج دون ملف عميل صحيح. يتطلب أول دخول اتصالًا بالخادم وبريد المالك المصرّح به.

```sh
flutter pub get --enforce-lockfile
dart run build_runner build --build-filter=lib/data/database.g.dart
flutter analyze --no-pub --fatal-infos
flutter test --no-pub
python -m unittest discover -s tool -p 'test_ipa.py' -v
```

## Android

يتطلب البناء القياسي Java 17 وAndroid SDK 36 وNDK المطابق لـ Flutter وإعداد `TAMAREENI_KEY_PROPERTIES` بملف توقيع خاص خارج Git. مفاتيح الملف هي `storeFile` و`storePassword` و`keyAlias` و`keyPassword`. استخدم شهادة الإصدار السابقة لتحديث التطبيق فوق النسخة المثبتة.

```sh
flutter build apk --release --dart-define-from-file=config/client.local.json
```

لا تحذف التطبيق عند التحديث. صدّر نسخة كاملة مع الصور بامتداد `.tamareeni` قبل النقل أو تغيير الحساب. راجع [النسخ والاستعادة](BACKUP_RESTORE_AR.md). يحتفظ التطبيق بقاعدة SQLite في مجلد الدعم الخاص. لا ينقل التثبيت وحده ملفاتك بين الهاتفين.

المستودع مخصص لعميل الهاتف. تبقى سجلات التحقق القديمة وإعدادات النشر الفعلية وترحيلات الخادم الخاصة خارج حزمة Git. بيانات التغذية المرفقة قوالب وليست سجل استهلاك فعليًا.
