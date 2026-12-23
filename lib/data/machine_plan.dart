import '../core/model.dart';
import 'seed.dart';
import '../features/video/video_catalog.dart';
import '../features/video/machine_media.dart';

const machineTemplate = 'machines_dumbbells_v2';
const learningNote =
    'أول أسبوعين: حمل يترك 3–4 عدات ممكنة بأداء سليم، ثم 2–3 حسب التحكم والتعافي. لا يلزم الفشل العضلي. اطلب من مدرب النادي تعلم ضبط الجهاز أول مرة.';
const warmupNote =
    '5–7 دقائق نشاط خفيف، ثم مجموعة أو مجموعتان تمهيديتان لأول حركة كبيرة. عند تعلم جهاز جديد أضف مجموعة تعريفية خفيفة. الإحماء منفصل عن مجموعات العمل.';

// Equipment is a catalogue, not an assertion about a particular club or model.
List<Json> machineEquipment() {
  Json e(
    String id,
    String ar,
    String en,
    String type, [
    List<String> aliases = const [],
  ]) => {
    'id': 'eq_$id',
    'nameAr': ar,
    'nameEn': en,
    'type': type,
    'aliases': aliases,
    'genericExample': true,
  };
  return [
    e('leg_press', 'جهاز دفع الأرجل', 'Leg Press Machine', 'machine'),
    e(
      'leg_curl',
      'جهاز ثني الركبتين جالسًا',
      'Seated Leg Curl Machine',
      'machine',
    ),
    e(
      'hip_thrust',
      'جهاز دفع الورك',
      'Hip Thrust Machine / Glute Drive',
      'machine',
      ['جلوت درايف', 'Glute Drive'],
    ),
    e('leg_extension', 'جهاز مد الركبتين', 'Leg Extension Machine', 'machine'),
    e(
      'standing_calf',
      'جهاز السمانة واقفًا',
      'Standing Calf Raise Machine',
      'machine',
    ),
    e('abduction', 'جهاز إبعاد الفخذين', 'Hip Abduction Machine', 'machine', [
      'خارج الفخذ',
      'Abductor',
    ]),
    e('adduction', 'جهاز تقريب الفخذين', 'Hip Adduction Machine', 'machine', [
      'داخل الفخذ',
      'Adductor',
    ]),
    e('chest_press', 'جهاز ضغط الصدر', 'Chest Press Machine', 'machine'),
    e('db', 'دامبل', 'Dumbbells', 'dumbbell', ['دمبل', 'دنبل', 'dumbbell']),
    e(
      'incline_bench',
      'بنش مائل قابل للضبط',
      'Adjustable Incline Bench',
      'bench',
      ['مقعد مائل', 'Incline Bench'],
    ),
    e(
      'pec_deck',
      'جهاز تفتيح الصدر والكتف الخلفي',
      'Pec Deck / Pectoral Fly / Rear Deltoid Machine',
      'machine',
      ['فراشة', 'رفرفة خلفية', 'Pectoral Fly', 'Reverse Pec Deck'],
    ),
    e(
      'cable',
      'جهاز كابل قابل لضبط البكرة',
      'Adjustable Cable Pulley',
      'cable',
      ['كيبل', 'سلك', 'Cable Machine', 'High Cable Pulley'],
    ),
    e('rope', 'حبل', 'Rope Attachment', 'attachment'),
    e('d_handle', 'مقبض فردي', 'Single D-Handle', 'attachment', [
      'مقبض D',
      'D Handle',
    ]),
    e('straight_bar', 'بار مستقيم', 'Straight Bar Attachment', 'attachment'),
    e('ab_crunch', 'جهاز كرنش البطن', 'Abdominal Crunch Machine', 'machine'),
    e('lat', 'جهاز السحب العلوي', 'Lat Pulldown Machine', 'machine'),
    e('row', 'جهاز السحب الأفقي بالكابل', 'Seated Cable Row Machine', 'cable'),
    e('preacher', 'جهاز بايسبس بريتشر', 'Preacher Curl Machine', 'machine', [
      'بنش سكوت',
      'Preacher',
    ]),
    e('bench', 'بنش لإسناد الساعد / مقعد مستوٍ', 'Flat Bench', 'bench', [
      'مقعد',
      'Bench',
    ]),
    e('shoulder', 'جهاز ضغط الكتفين', 'Shoulder Press Machine', 'machine'),
    e('mat', 'بساط تمرين', 'Exercise Mat', 'mat'),
    e('support', 'دعامة ثابتة للتوازن', 'Stable Support', 'support'),
    e(
      'seated_calf',
      'جهاز السمانة جالسًا',
      'Seated Calf Raise Machine',
      'machine',
    ),
    e(
      'lying_curl',
      'جهاز ثني الركبتين مستلقيًا',
      'Lying Leg Curl Machine',
      'machine',
    ),
    e(
      'incline_press',
      'جهاز ضغط الصدر المائل بالألواح',
      'Plate Loaded Incline Chest Press Machine',
      'machine',
    ),
  ];
}

List<Json> machineExercises() {
  final old = {for (final e in seedExercises()) e['id'] as String: copy(e)};
  final equipment = {for (final e in machineEquipment()) e['id']: e};
  void define(
    String id,
    String ar,
    String en,
    List<String> tools,
    String load,
    List<String> primary,
    List<String> secondary,
    int sets,
    int min,
    int max,
    int rest, {
    String? setup,
    String? steps,
    String? errors,
    String mode = 'together',
    String unit = 'reps',
    List<String> alternatives = const [],
    bool optional = false,
    bool addition = false,
  }) {
    final base = old[id] ?? copy(old['leg_press']!);
    final required = tools.map((t) => copy(equipment['eq_$t']!)).toList();
    old[id] = {
      ...base,
      'id': id,
      'name': ar,
      'english': en,
      'exerciseNameAr': ar,
      'exerciseNameEn': en,
      'equipmentIds': required.map((e) => e['id']).toList(),
      'equipment': required,
      'tool': required.map((e) => e['nameAr']).join(' + '),
      'toolEnglish': required.map((e) => e['nameEn']).join(' + '),
      'load': load,
      'loadBasis': load == 'machine' ? 'stack' : load,
      'equipmentId': load == 'machine' || load == 'added'
          ? '${id}_default'
          : '',
      'mode': mode,
      'sideMethod': mode == 'separate' ? 'separate' : 'together',
      'unit': unit,
      'targetSets': sets,
      'min': min,
      'max': max,
      'rest': rest,
      'primary': primary,
      'secondary': secondary,
      'alternatives': alternatives,
      'optional': optional,
      'enabled': !optional,
      'addition': addition,
      'templateId': machineTemplate,
      'volumePolicy': 'recorded',
      'setup': setup ?? base['setup'],
      'steps': steps ?? base['steps'],
      'errors': errors ?? base['errors'],
      'plannedGrams': null,
      'stepGrams': null,
      'notes': '',
      'favorite': false,
      'equipmentNotes': '',
      'reviewed': '2026-12-04',
      'archived': false,
      'loadExample': load == 'perHand'
          ? 'مثال توضيحي فقط: دامبل 5 كجم في كل يد، و10 عدات معًا: أدخل 5 في الوزن و10 في العدات؛ لا تدخل 10 كجم أو 20 عدة.'
          : load == 'body'
          ? 'وزن الجسم: اترك الوزن فارغًا. سجّل ${unit == 'seconds'
                ? 'الثواني لكل جهة'
                : mode == 'separate'
                ? 'العدات لكل جهة بعد تنفيذها'
                : 'العدات الفعلية'}؛ لا تسجله صفر كيلوجرام كحمل جهاز.'
          : load == 'added'
          ? 'مثال توضيحي فقط: لوحان 5 كجم: أدخل مجموع الألواح المضافة 10 كجم. لا تفترض وزن ذراع الجهاز.'
          : 'مثال توضيحي فقط: إذا أظهرت حزمة الجهاز 10 كجم، فأدخل 10 كجم ثم العدات الفعلية. هذا مثال وليس وزن بداية. لا تقارن أجهزة مختلفة.',
    };
  }

  define(
    'leg_press',
    'دفع الأرجل',
    'Leg Press',
    ['leg_press'],
    'machine',
    ['quads', 'glutes'],
    ['hamstrings'],
    2,
    10,
    12,
    120,
  );
  define(
    'leg_curl',
    'ثني الركبتين جالسًا',
    'Seated Leg Curl',
    ['leg_curl'],
    'machine',
    ['hamstrings'],
    ['calves'],
    2,
    10,
    15,
    90,
    alternatives: ['lying_leg_curl'],
  );
  define(
    'machine_hip_thrust',
    'دفع الورك بالجهاز',
    'Machine Hip Thrust',
    ['hip_thrust'],
    'machine',
    ['glutes'],
    ['hamstrings', 'abs'],
    2,
    10,
    15,
    120,
    setup: 'تعرف على جهاز دفع الورك، وليس جهاز ركل الساق للخلف. اضبط مسند الظهر ومنصة القدمين ووسادة أو حزام الحوض وفق تعليمات جهازك. يعلّمك المدرب تحرير قفل الأمان. حدّد هل الحمل حزمة بالكيلوجرام أم ألواح مضافة من إعداد الحمل.',
    steps: 'ثبّت القدمين والحوض أسفل الوسادة. ازفر وارفع الحوض بمد الورك حتى يصطف الجذع والفخذان دون تقويس أسفل الظهر. توقف قليلًا ثم اخفض بتحكم، وأعد قفل الأمان عند الانتهاء.',
    errors: 'الضغط بالرقبة، تقويس الظهر بدل مد الورك، وضع الوسادة على البطن، تجاهل قفل الجهاز.',
    alternatives: ['glute_bridge', 'db_glute_bridge'],
  );
  define(
    'leg_extension',
    'مد الركبتين بالجهاز',
    'Leg Extension',
    ['leg_extension'],
    'machine',
    ['quads'],
    [],
    2,
    10,
    15,
    90,
  );
  define(
    'standing_machine_calf',
    'رفع السمانة واقفًا بالجهاز',
    'Standing Machine Calf Raise',
    ['standing_calf'],
    'machine',
    ['calves'],
    [],
    2,
    12,
    20,
    90,
    setup: 'اضبط وسادتي الكتفين وارتفاع البداية وفق ملصق الجهاز. ضع مقدمة القدمين على الحافة والكعبين حرين، وأمسك المقابض للتوازن مع ركبتين غير مقفلتين.',
    steps: 'ازفر وارفع الكعبين ببطء مع ثبات الجذع. توقف في الأعلى ثم اخفض ضمن مدى الكاحل المريح دون ارتداد. أعد الجهاز إلى موضع الأمان قبل الخروج.',
    errors: 'نط الكعبين، قفل الركبتين بعنف، تحريك الحوض، حمل يمنع التحكم.',
    alternatives: ['supported_db_calf', 'seated_calf_machine'],
  );
  define(
    'hip_abduction',
    'إبعاد الفخذين بالجهاز',
    'Machine Hip Abduction',
    ['abduction'],
    'machine',
    ['glutes'],
    [],
    1,
    12,
    20,
    60,
    setup: 'اختر وضع الإبعاد: الوسائد خارج الفخذين. اضبط مدى البداية بحيث تجلس مستندًا دون شد مؤلم في الورك. قد يشارك الجهاز نفسه حركة التقريب بإعداد مختلف.',
    steps: 'ثبت الحوض والظهر، وازفر مع فتح الفخذين للخارج ضمن مدى مريح. عد بهدوء دون اصطدام حزمة الأوزان.',
    errors: 'اندفاع الجذع، رفع الحوض، فتح أوسع من التحكم، استخدام وضع التقريب بالخطأ.',
    addition: true,
  );
  define(
    'hip_adduction',
    'تقريب الفخذين بالجهاز',
    'Machine Hip Adduction',
    ['adduction'],
    'machine',
    ['adductors'],
    ['glutes'],
    1,
    12,
    20,
    60,
    setup: 'اختر وضع التقريب: الوسائد داخل الفخذين. ابدأ بفتحة مريحة وفق تعليمات الجهاز دون فرض تمدد كبير. ثبّت القدمين على مسندي الجهاز إن وُجدا.',
    steps: 'ازفر وقرّب الفخذين ببطء ضد الوسائد، ثم افتحهما بتحكم إلى وضع البداية. يبقى الحوض مستندًا.',
    errors: 'مدى بداية مؤلم، الارتداد، استخدام وضع الإبعاد، حبس النفس.',
    addition: true,
  );
  define(
    'chest_press',
    'ضغط الصدر بالجهاز',
    'Machine Chest Press',
    ['chest_press'],
    'machine',
    ['chest'],
    ['front_delts', 'triceps'],
    2,
    8,
    12,
    120,
    alternatives: ['flat_db'],
  );
  define(
    'incline_db',
    'ضغط الصدر المائل بالدامبل',
    'Incline Dumbbell Press',
    ['db', 'incline_bench'],
    'perHand',
    ['chest'],
    ['front_delts', 'triceps'],
    2,
    8,
    12,
    120,
    alternatives: ['incline_plate_press'],
  );
  define(
    'pec_deck',
    'تفتيح الصدر بالجهاز',
    'Machine Chest Fly',
    ['pec_deck'],
    'machine',
    ['chest'],
    ['front_delts'],
    2,
    10,
    15,
    90,
  );
  define(
    'rope_pushdown',
    'دفع الترايسبس بالحبل',
    'Rope Triceps Pushdown',
    ['cable', 'rope'],
    'machine',
    ['triceps'],
    [],
    2,
    10,
    15,
    90,
    setup: 'ثبّت الحبل في بكرة علوية وتأكد من قفل المشبك. قف ثابتًا والمرفقان قرب الجذع؛ اختر حملًا خفيفًا للتعلم.',
    steps: 'ازفر ومد المرفقين لخفض طرفي الحبل قرب جانبي الفخذين دون تحريك الكتفين. عد ببطء مع بقاء العضدين بجانب الجسم.',
    errors: 'التأرجح، تحميل وزن الجسم على الحبل، إبعاد المرفقين، ثني الرسغ.',
  );
  define(
    'overhead_rope_extension',
    'مد الترايسبس فوق الرأس بالكابل',
    'Overhead Rope Triceps Extension',
    ['cable', 'rope'],
    'machine',
    ['triceps'],
    [],
    1,
    10,
    15,
    90,
    setup: 'استخدم بكرة قابلة للضبط وحبلًا مثبتًا. اطلب من المدرب تعلم موضع البكرة وطريقة الدخول الآمنة؛ اختر موضعًا يسمح بالحبل خلف الرأس والعضدين قرب الأذنين دون ألم.',
    steps: 'ثبت الجذع في وقفة مريحة. ازفر ومد المرفقين للأمام والأعلى مع بقاء العضدين ثابتين، ثم اثنهما ببطء. استخدم مقاومة خفيفة، وتجاوز هذه الإضافة مؤقتًا إذا لم تتقن الإعداد أو ظهر ألم بالكتف.',
    errors: 'تقويس الظهر، تحريك الكتفين، مدى مؤلم أو حمل يمنع تثبيت العضدين.',
    addition: true,
  );
  define(
    'machine_crunch',
    'كرنش البطن بالجهاز',
    'Machine Abdominal Crunch',
    ['ab_crunch'],
    'machine',
    ['abs'],
    [],
    2,
    10,
    15,
    60,
    setup: 'اضبط المقعد والوسادة أو المقابض حسب ملصق الجهاز لتكون حركة الانثناء مريحة. ثبت القدمين والحوض دون ضغط على الرقبة.',
    steps: 'ازفر وقرّب القفص الصدري من الحوض بانثناء متحكم للجذع. عد ببطء دون رمي الوزن أو السحب بالذراعين.',
    errors: 'الشد بالرقبة، دفع الوزن بالورك، ارتداد الجذع أو حبس النفس.',
    alternatives: ['crunch'],
  );
  define(
    'pallof',
    'ضغط بالوف لمقاومة دوران الجذع',
    'Cable Pallof Press',
    ['cable', 'd_handle'],
    'machine',
    ['obliques', 'abs'],
    [],
    1,
    8,
    12,
    60,
    mode: 'separate',
    setup: 'ثبّت مقبضًا فرديًا ببكرة في مستوى الصدر. قف بجانب الكابل وقدماك ثابتتان. أمسك المقبض باليدين قرب عظمة الصدر وابتعد بما يكفي لمقاومة خفيفة.',
    steps: 'ازفر وادفع اليدين أمام الصدر دون لف الخصر أو الكتفين نحو الجهاز، ثم أعد المقبض بتحكم. نفّذ عدات الجهة الأولى ثم استدر للأخرى. مجموعة واحدة تشمل الجهتين والراحة بعدهما.',
    errors: 'الدوران مع المقبض، الميل بالجذع، مقاومة تسحبك من وضعك.',
  );
  define(
    'lat_pulldown',
    'سحب علوي أمام الصدر',
    'Lat Pulldown',
    ['lat'],
    'machine',
    ['lats'],
    ['biceps', 'mid_back'],
    2,
    8,
    12,
    120,
  );
  define(
    'row',
    'سحب أفقي جالس بالكابل',
    'Seated Cable Row',
    ['row'],
    'machine',
    ['mid_back', 'lats'],
    ['biceps', 'rear_delts'],
    2,
    8,
    12,
    120,
  );
  define(
    'straight_arm_pulldown',
    'سحب بالكابل بذراعين شبه مستقيمتين',
    'Straight-Arm Cable Pulldown',
    ['cable', 'straight_bar'],
    'machine',
    ['lats'],
    ['triceps', 'abs'],
    1,
    10,
    15,
    90,
    setup: 'ثبّت البار المستقيم في بكرة علوية. قف للخلف قليلًا مع ثني بسيط للركبتين وميل خفيف من الورك؛ المرفقان مثنيان قليلًا وثابتان.',
    steps: 'ازفر وحرك الذراعين من مفصل الكتف حتى يقترب البار من الفخذين، ثم عد ببطء دون تقويس الظهر. خفف هذه الإضافة أو تجاوزها عند صعوبة التعلم أو التعب.',
    errors: 'تحويل الحركة لدفع ترايسبس بثني المرفقين، تقويس الظهر، التأرجح.',
    addition: true,
  );
  define(
    'preacher_machine',
    'بايسبس بريتشر بالجهاز',
    'Machine Preacher Curl',
    ['preacher'],
    'machine',
    ['biceps'],
    ['forearms'],
    2,
    10,
    15,
    90,
    setup: 'ارفع المقعد حتى يرتكز العضدان براحة على الوسادة ويقترب المرفقان من محور الجهاز. اختر القبضة المريحة ولا تحمل الكتف وزن جسمك.',
    steps: 'ازفر واثن المرفقين لرفع المقبض دون رفع العضدين عن الوسادة. اخفض ببطء إلى مدى مريح دون قفل عنيف للمرفق.',
    errors: 'رفع الكتفين، ترك الوسادة، الارتداد في أسفل الحركة.',
    alternatives: ['db_curl'],
  );
  define(
    'hammer',
    'بايسبس هامر بالدامبل',
    'Dumbbell Hammer Curl',
    ['db'],
    'perHand',
    ['biceps'],
    ['forearms'],
    2,
    10,
    15,
    90,
  );
  define(
    'wrist_flex',
    'ثني الرسغ بالدامبل مع إسناد الساعد',
    'Supported Dumbbell Wrist Curl',
    ['db', 'bench'],
    'perHand',
    ['forearms'],
    [],
    1,
    12,
    20,
    60,
  );
  define(
    'wrist_extend',
    'مد الرسغ بالدامبل مع إسناد الساعد',
    'Supported Dumbbell Wrist Extension',
    ['db', 'bench'],
    'perHand',
    ['forearms'],
    [],
    1,
    12,
    20,
    60,
  );
  define(
    'shoulder_press',
    'ضغط الكتفين بالجهاز',
    'Machine Shoulder Press',
    ['shoulder'],
    'machine',
    ['front_delts', 'side_delts'],
    ['triceps'],
    2,
    8,
    12,
    120,
    alternatives: ['seated_db_shoulder'],
  );
  define(
    'lateral_raise',
    'رفرفة جانبية بالدامبل',
    'Dumbbell Lateral Raise',
    ['db'],
    'perHand',
    ['side_delts'],
    ['traps'],
    2,
    12,
    15,
    90,
  );
  define(
    'reverse_pec',
    'تفتيح عكسي للكتف الخلفي',
    'Reverse Pec Deck',
    ['pec_deck'],
    'machine',
    ['rear_delts'],
    ['mid_back', 'traps'],
    2,
    12,
    15,
    90,
  );
  define(
    'db_shrug',
    'رفع الكتفين للترابيس بالدامبل',
    'Dumbbell Shrug',
    ['db'],
    'perHand',
    ['traps'],
    ['forearms'],
    1,
    10,
    15,
    90,
    setup: 'قف ثابتًا والدامبلان بجانب الجسم والذراعان ممدودتان والرسغان محايدان. ابدأ بحمل يمكنك خفضه ببطء.',
    steps: 'ازفر وارفع الكتفين للأعلى دون تدويرهما، ثم اخفضهما ببطء. يبقى الرأس والجذع ثابتين والوزن المسجل لدامبل واحد.',
    errors: 'تدوير الكتفين، دفع الرأس للأمام، القفز أو التأرجح.',
  );
  define(
    'dead_bug',
    'الحشرة الميتة للبطن',
    'Dead Bug',
    ['mat'],
    'body',
    ['abs'],
    ['obliques'],
    2,
    6,
    10,
    60,
    mode: 'separate',
  );
  define(
    'side_plank',
    'بلانك جانبي من الركبتين',
    'Kneeling Side Plank',
    ['mat'],
    'body',
    ['obliques'],
    ['abs', 'glutes', 'side_delts'],
    1,
    10,
    20,
    60,
    mode: 'separate',
    unit: 'seconds',
  );
  define(
    'cable_external_rotation',
    'دوران الكتف للخارج بالكابل',
    'Cable Shoulder External Rotation',
    ['cable', 'd_handle'],
    'machine',
    ['rotator_cuff'],
    ['rear_delts'],
    1,
    12,
    15,
    60,
    mode: 'separate',
    optional: true,
    setup: 'اختياري بعد التعلم فقط. ضع البكرة قرب مستوى المرفق والمقبض في اليد الأبعد عن الجهاز، والمرفق مثنيًا قرب 90 درجة وملاصقًا للجذع. اطلب من المدرب تعليم الإعداد بأخف مقاومة.',
    steps: 'حافظ على العضد قرب جانب الجسم ودوّر الساعد للخارج ضمن مدى غير مؤلم ثم عد ببطء. نفذ كل ذراع منفصلة؛ الراحة بعد الذراعين. إذا كانت أقل مقاومة أكبر من التحكم فاتركه؛ ليس علاجًا لإصابة أو ضمانًا للوقاية.',
    errors: 'رفع المرفق بعيدًا عن الجذع، لف الخصر، مقاومة كبيرة أو مدى مؤلم.',
  );
  define(
    'glute_bridge',
    'جسر الأرداف الأرضي',
    'Floor Glute Bridge',
    ['mat'],
    'body',
    ['glutes'],
    ['hamstrings', 'abs'],
    2,
    10,
    15,
    120,
    alternatives: ['db_glute_bridge'],
  );
  define(
    'db_glute_bridge',
    'جسر الأرداف بالدامبل',
    'Dumbbell Glute Bridge',
    ['db', 'mat'],
    'added',
    ['glutes'],
    ['hamstrings', 'abs'],
    2,
    10,
    15,
    120,
    setup: 'بعد إتقان النسخة الأرضية، استلق بثني الركبتين وضع دامبلًا واحدًا ثابتًا فوق مقدمة الحوض مع حماية مريحة للضغط؛ أمسكه لمنع انزلاقه.',
    steps: 'ازفر وارفع الحوض دون تقويس الظهر، ثم اخفضه ببطء. سجّل وزن الدامبل المضاف وحده، ولا تضف وزن جسمك.',
    errors: 'وضع الوزن على البطن، انزلاق الدامبل، الدفع بالرقبة.',
  );
  define(
    'supported_db_calf',
    'رفع السمانة بالدامبل مع دعامة ثابتة',
    'Supported Dumbbell Calf Raise',
    ['db', 'support'],
    'added',
    ['calves'],
    [],
    2,
    12,
    20,
    90,
    setup: 'قف على أرض ثابتة، وأمسك دعامة ثابتة بيد للتوازن ودامبلًا واحدًا باليد الأخرى. ابدأ على القدمين معًا.',
    steps: 'ارفع الكعبين ببطء، توقف أعلى الحركة ثم اخفضهما بتحكم دون ارتداد. سجّل وزن الدامبل المحمول فقط؛ لا تدخل وزن الجسم.',
    errors: 'الاعتماد على الدعامة لرفع الجسم، النط، ميل الكاحل.',
  );
  define(
    'seated_calf_machine',
    'رفع السمانة جالسًا بالجهاز',
    'Seated Calf Raise Machine',
    ['seated_calf'],
    'added',
    ['calves'],
    [],
    2,
    12,
    20,
    90,
    setup: 'اجلس وضع مقدمة القدمين على اللوح والوسادة فوق الفخذين قرب الركبتين. تعلم قفل الأمان. الافتراضي حمل الألواح المضافة؛ غيّر أساس الحمل إن كان جهازك بحزمة أوزان.',
    steps: 'ازفر وارفع الكعبين بتحكم، ثم اخفضهما ببطء ضمن مدى مريح. أعد قفل الأمان قبل الخروج. سجله منفصلًا عن الجهاز الواقف.',
    errors: 'الارتداد، تحريك الورك، نسيان قفل الأمان.',
  );
  define(
    'lying_leg_curl',
    'ثني الركبتين مستلقيًا',
    'Lying Leg Curl',
    ['lying_curl'],
    'machine',
    ['hamstrings'],
    ['calves'],
    2,
    10,
    15,
    90,
    setup: 'استلق على البطن وحاذ الركبتين مع محور الجهاز، والوسادة خلف أسفل الساق فوق الكعب. اضبط المقابض والوسادة حسب تعليماته.',
    steps: 'ازفر واثن الركبتين لرفع الوسادة مع بقاء الحوض على المسند، ثم اخفض بتحكم دون صدم الحزمة.',
    errors: 'رفع الحوض، تقويس الظهر، تحريك الوزن بسرعة.',
  );
  define(
    'flat_db',
    'ضغط دامبل مستوٍ',
    'Flat Dumbbell Press',
    ['db', 'bench'],
    'perHand',
    ['chest'],
    ['front_delts', 'triceps'],
    2,
    8,
    12,
    120,
  );
  define(
    'incline_plate_press',
    'ضغط الصدر المائل بالجهاز',
    'Incline Machine Chest Press',
    ['incline_press'],
    'added',
    ['chest'],
    ['front_delts', 'triceps'],
    2,
    8,
    12,
    120,
    setup: 'اضبط المقعد في جهاز الضغط المائل بالألواح لتكون المقابض قرب أعلى الصدر، والظهر مسنود والقدمان ثابتتان. تعلم وسيلة بدء الحركة الآمنة وفق الجهاز.',
    steps: 'ازفر وادفع المقابض للأعلى والأمام ثم عد بتحكم. سجّل مجموع الألواح المضافة على الجانبين دون افتراض وزن الذراع. إن كان جهازك بحزمة فغيّر أساس الحمل والجهاز قبل التسجيل.',
    errors: 'رفع الحوض، نزول أعمق من مدى التحكم، خلط حمل الألواح مع جهاز حزمة.',
  );
  define(
    'db_curl',
    'بايسبس دامبل براحة اليد للأعلى',
    'Supinated Dumbbell Curl',
    ['db'],
    'perHand',
    ['biceps'],
    ['forearms'],
    2,
    10,
    15,
    90,
    setup: 'قف ثابتًا والذراعان بجانب الجسم وراحتا اليدين للأمام، والرسغان مستقيمان.',
    steps: 'ازفر واثن المرفقين لرفع الدامبلين معًا دون تحريك العضدين، ثم اخفض ببطء. أدخل وزن الدامبل الواحد والعدات المنفذة لكل ذراع دون مضاعفة.',
    errors: 'التأرجح، دفع المرفقين للأمام، ثني الرسغ.',
  );
  define(
    'seated_db_shoulder',
    'ضغط الكتف بالدامبل جالسًا',
    'Seated Dumbbell Shoulder Press',
    ['db', 'incline_bench'],
    'perHand',
    ['front_delts', 'side_delts'],
    ['triceps'],
    2,
    8,
    12,
    120,
    setup: 'اضبط مسند البنش لوضع قائم مريح وثبّت القدمين. ابدأ بالدامبلين قرب الكتفين مع إسناد الظهر.',
    steps: 'ازفر وادفع الدامبلين للأعلى معًا ضمن مدى مريح ثم اخفض ببطء. سجّل وزن دامبل واحد وعدات الذراع الواحدة.',
    errors: 'تقويس الظهر، رفع الحوض، نزول مؤلم أو دفع بالرجلين.',
  );
  final legacyEquipment = <String, List<String>>{
    'incline_machine': ['incline_press'],
    'pushdown': ['cable'],
    'crunch': ['mat'],
    'front_plank': ['mat'],
    'calf_raise': ['support'],
  };
  for (final exercise in old.values) {
    if (exercise['equipmentIds'] == null) {
      final required = (legacyEquipment[exercise['id']] ?? <String>[])
          .map((id) => copy(equipment['eq_$id']!))
          .toList();
      exercise.addAll({
        'exerciseNameAr': exercise['name'],
        'exerciseNameEn': exercise['english'],
        'equipmentIds': required.map((e) => e['id']).toList(),
        'equipment': required,
        'toolEnglish': required.map((e) => e['nameEn']).join(' + '),
        'sideMethod': exercise['mode'] == 'separate' ? 'separate' : 'together',
        'optional': false,
        'enabled': true,
        'loadBasis': exercise['load'] == 'machine' ? 'stack' : exercise['load'],
      });
    }
    final id = exercise['id'] as String;
    if (machinePhotoSources.containsKey(id)) {
      exercise['source'] = machinePhotoSources[id];
    }
    if (exerciseVideos.containsKey(id)) {
      exercise['source'] = exerciseVideos[id]!.watchUrl.toString();
    }
    if (id == 'supported_db_calf') exercise['source'] = 'https://www.mayoclinic.org/healthy-lifestyle/fitness/multimedia/calf-raise/vid-20084681';
    exercise['sourceNote'] = 'الشرح العربي معد لهذه الخطة. الوسائط أمثلة عامة للحركة والأداة وقد يختلف جهاز النادي؛ تعلم الضبط من تعليمات جهازك ومدرب النادي.';
  }
  old['db_glute_bridge']!['loadExample'] = 'مثال توضيحي فقط: دامبل واحد 5 كجم فوق الحوض، أدخل 5 كجم حملًا مضافًا دون وزن الجسم.';
  old['supported_db_calf']!['loadExample'] = 'مثال توضيحي فقط: دامبل واحد 5 كجم ويد أخرى للدعامة، أدخل 5 كجم حملًا مضافًا والعدات للقدمين معًا، دون وزن الجسم.';
  return old.values.toList();
}

List<Json> machineDays(List<Json> exercises) {
  final byId = {for (final e in exercises) e['id']: e};
  Json day(String id, String name, int weekday, List<String> slots) => {
    'id': id,
    'name': name,
    'weekday': weekday,
    'hour': 18,
    'minute': 0,
    'version': 2,
    'templateId': machineTemplate,
    'warmup': warmupNote,
    'learning': learningNote,
    'exercises': slots.map((id) => copy(byId[id]!)).toList(),
  };
  return [
    day('legs', 'أرجل فقط', 6, [
      'leg_press',
      'leg_curl',
      'machine_hip_thrust',
      'leg_extension',
      'standing_machine_calf',
      'hip_abduction',
      'hip_adduction',
    ]),
    day('chest', 'صدر وترايسبس وبطن', 1, [
      'chest_press',
      'incline_db',
      'pec_deck',
      'rope_pushdown',
      'overhead_rope_extension',
      'machine_crunch',
      'pallof',
    ]),
    day('back', 'ظهر وبايسبس وساعدان', 3, [
      'lat_pulldown',
      'row',
      'straight_arm_pulldown',
      'preacher_machine',
      'hammer',
      'wrist_flex',
      'wrist_extend',
    ]),
    day('shoulders', 'أكتاف وترابيس وبطن وجوانب', 5, [
      'shoulder_press',
      'lateral_raise',
      'reverse_pec',
      'db_shrug',
      'dead_bug',
      'side_plank',
      'cable_external_rotation',
    ]),
  ];
}

String equipmentAr(Json ex) => maps(ex['equipment']).isEmpty
    ? ex['tool'] as String? ?? ''
    : maps(ex['equipment']).map((e) => e['nameAr']).join(' + ');
String equipmentEn(Json ex) => ex['toolEnglish'] as String? ?? '';
String searchText(Json ex) => [
  ex['name'],
  ex['english'],
  ex['exerciseNameAr'],
  ex['exerciseNameEn'],
  ex['tool'],
  ex['toolEnglish'],
  ...maps(
    ex['equipment'],
  ).expand((e) => [e['nameAr'], e['nameEn'], ...(e['aliases'] as List? ?? [])]),
].join(' ').toLowerCase();
bool searchMatches(Json ex, String query) => query
    .trim()
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .every(searchText(ex).contains);
