# مصادر الأصول — 2.4.0

## الأصول الجديدة في مصدر 2.5

12 صورة وبنرًا أُنشئت بأداة ImageGen المدمجة لهذا التطبيق، وحُفظت كأصول JPEG محلية في assets/editorial. قائمة الأوامر والإصدارات والأحجام والبصمات في assets/editorial/manifest.json. الصور توضيحية؛ صور الأطباق لا تُستعمل لقياس الكميات أو إثبات القيم الغذائية، وبنر التقدم لا يمثل صورة مستخدم. صور التطور الفعلية يضيفها المستخدم بنفسه. حزمة supabase_flutter 2.18.3 وتبعياتها تحت تراخيص الحزم الأصلية المعروضة عبر صفحة تراخيص Flutter.

## فيديوهات الأداء

23 رابطًا إلى صفحات الناشرين الأصلية على YouTube؛ لا توجد ملفات فيديو منسوخة أو معاد توزيعها في APK أو المصدر. يعرض التطبيق مشغّل YouTube الرسمي وأدواته ونسبة الناشر، مع رابط المشاهدة الخارجي. القائمة مع العناوين وأسماء الناشرين ونتائج oEmbed في assets/posters/video_sources.json وVIDEO_SOURCES.md.

لدمج WebView استخدمنا هوية الحزمة كـbaseUrl وstrict-origin-when-cross-origin، وفق [متطلبات مشغّل YouTube](https://developers.google.com/youtube/terms/required-minimum-functionality). الحد الأدنى لمنفذ العرض ومعالجة أحداث التشغيل موثقان في [IFrame API](https://developers.google.com/youtube/iframe_api_reference). التضمين لا ينقل ملكية الفيديوهات، وقد تتغير إتاحتها.

## الصور المحلية

21 صورة من [free-exercise-db](https://github.com/yuhonas/free-exercise-db)، commit f00c92c7dcf1216a928a52c3706c7ce8e2f71ed5، تحت Unlicense كما في المستودع. نص الترخيص داخل assets/posters/UNLICENSE.txt، وروابط الملفات وبصماتها في sources.json. لم نستخدم فيديوهات مدفوعة أو ملفات GIF مجهولة الترخيص. لا تدخل أصول التشريح من الإصدار 2.0.0 في هذا الإصدار.

## المكتبات والخطوط

- liquid_glass_easy 5.2.0: MIT، مثبت بهذا الإصدار.
- webview_flutter وwebview_flutter_android 4.14.1 وurl_launcher 6.3.3: تراخيص الحزم الرسمية، معروضة في صفحة تراخيص Flutter.
- Cairo: SIL Open Font License، النص assets/fonts/OFL.txt.
- Material Icons وFlutter: تراخيص التوزيعات الأصلية في صفحة التراخيص داخل «حول التطبيق والمصادر».
# صور خطة الأجهزة 2.7

الصور الـ26 الجديدة في assets/posters، المحددة في machine_sources.json، من free-exercise-db بترخيص Unlicense / public domain، وثُبتت على commit f00c92c7dcf1216a928a52c3706c7ce8e2f71ed5. تتضمن القائمة الرابط الأصلي وبصمة SHA256 لكل ملف. الصور أمثلة عامة للأداة والحركة، وليست صور جهاز مستخدم. رسم supported_db_calf برمجته أصلية في lib/ui/calf_guide.dart، مسترشدًا بوصف Mayo Clinic المذكور في MACHINE_PLAN_V2.md؛ ليس صورة من Mayo أو فيديو منقولًا.

