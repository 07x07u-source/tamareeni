import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'model.dart';

String loadPlanId(Json exercise) =>
    'load_${sha256.convert(utf8.encode(scope(exercise)))}';
String deviceName(Json exercise) {
  final value = exercise['equipmentId'] as String? ?? '';
  final setups = maps(exercise['equipmentSetup']);
  final named = setups
      .map(
        (s) => (s['deviceLabel'] as String? ?? '').isNotEmpty
            ? s['deviceLabel']
            : s['model'],
      )
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .firstOrNull;
  if (named != null &&
      (value.isEmpty || value == '${exercise['id']}_default')) {
    return named;
  }
  return value.isEmpty
      ? exercise['load'] == 'body'
            ? 'وزن الجسم'
            : exercise['load'] == 'perHand'
            ? 'دامبل'
            : 'أوزان حرة'
      : value == '${exercise['id']}_default'
      ? 'الجهاز الأساسي'
      : value;
}

// Fingerprint only the performance facts that justified an accepted change.
// Editing a note does not invalidate it; correcting kilograms, RIR or status does.
String loadHistoryStamp(Json exercise, List<Json> sessions, List<String> ids) {
  final byId = {for (final s in sessions) s['id']: s};
  final facts = ids.map((id) {
    final s = byId[id];
    if (s == null || s['_deleted'] == true) return {'id': id, 'missing': true};
    final e = maps(s['exercises'])
        .where((e) => scope(e) == scope(exercise))
        .firstOrNull;
    return {
      for (final key in ['id', 'status', 'localDate', 'startedAt', 'endedAt'])
        key: s[key],
      'exercise': e == null
          ? null
          : {
              for (final key in ['targetSets', 'min', 'max']) key: e[key],
              'sets': maps(e['sets'])
                  .map(
                    (set) => {
                      for (final key in [
                        'id',
                        'type',
                        'status',
                        'grams',
                        if (set['leftGrams'] != null) 'leftGrams',
                        'value',
                        'right',
                        'left',
                        'rir',
                        'pain',
                        if (set.containsKey('fatigue')) 'fatigue',
                        if (set.containsKey('poorForm')) 'poorForm',
                        'completedSides',
                      ])
                        key: set[key],
                    },
                  )
                  .toList(),
            },
    };
  }).toList();
  return sha256.convert(utf8.encode(jsonEncode(facts))).toString();
}

class LoadGuide {
  final String kind, title, detail;
  final int? startingGrams, candidateGrams, previousGrams;
  final List<String> sessionIds;
  const LoadGuide(
    this.kind,
    this.title,
    this.detail, {
    this.startingGrams,
    this.candidateGrams,
    this.previousGrams,
    this.sessionIds = const [],
  });
  bool get isChange => kind == 'increase' || kind == 'reduce';
}

// A transparent decision aid, not a body-weight-based guess or an automatic
// daily increment. Every accepted change is recalculated inside a transaction.
LoadGuide loadGuidance(
  Json ex,
  List<Json> sessions, {
  Json? plan,
  DateTime? now,
}) {
  now ??= DateTime.now();
  if (!hasLoad(ex) || ex['unit'] != 'reps') {
    return const LoadGuide(
      'unsupported',
      'الهدف هو الأداء',
      'تمارين وزن الجسم والمساعدة والثبات لا تحصل على زيادة حمل آلية. اتبع هدف العدات أو الثواني في خطتك.',
    );
  }
  final today = dateKey(now);
  final attempts = <({Json session, Json exercise, List<Json> work})>[];
  final ordered =
      sessions
          .where(
            (s) =>
                s['_deleted'] != true &&
                !active(s) &&
                s['status'] != 'cancelled',
          )
          .toList()
        ..sort(
          (a, b) => (b['startedAt'] as int? ?? 0).compareTo(
            a['startedAt'] as int? ?? 0,
          ),
        );
  for (final s in ordered) {
    final date = s['localDate'];
    if (date is! String ||
        date.compareTo(today) > 0 ||
        DateTime.tryParse(date) == null) {
      continue;
    }
    for (final old in maps(s['exercises'])) {
      if (scope(old) == scope(ex)) {
        attempts.add((
          session: s,
          exercise: old,
          work: maps(old['sets']).where((v) => v['type'] == 'work').toList(),
        ));
        break;
      }
    }
  }
  if (plan != null &&
      (plan['scope'] != scope(ex) ||
          plan['grams'] is! int ||
          (plan['grams'] as int) <= 0 ||
          (plan['acceptedAt'] as int? ?? 0) > now.millisecondsSinceEpoch)) {
    plan = null;
  }
  final sources = attempts
      .take(2)
      .map((v) => v.session['id'] as String)
      .toList();
  int? uniform(List<Json> work) {
    if (work.isEmpty ||
        work.any(
          (s) =>
              s['status'] != 'completed' ||
              s['grams'] is! int ||
              (s['leftGrams'] != null && s['grams'] != s['leftGrams']) ||
              (s['grams'] as int) <= 0 ||
              (ex['mode'] == 'separate' &&
                  !['right', 'left'].every(confirmedSides(s).contains)) ||
              !setValid(s, ex),
        )) {
      return null;
    }
    final weights = work.map((s) => s['grams'] as int).toSet();
    return weights.length == 1 ? weights.single : null;
  }

  int? latestWeight;
  for (final attempt in attempts) {
    final at = DateTime.parse(attempt.session['localDate'] as String);
    final age = DateTime(now.year, now.month, now.day).difference(at).inDays;
    if (age > 21 ||
        maps(attempt.exercise['sets']).any((s) => s['pain'] == true)) {
      continue;
    }
    latestWeight = uniform(attempt.work);
    if (latestWeight != null) break;
  }
  LoadGuide hold(String reason, {String kind = 'hold', int? start}) =>
      LoadGuide(
        kind,
        kind == 'review' ? 'راجع حمل البداية' : 'حافظ على الحمل',
        reason,
        startingGrams: start ?? latestWeight,
        previousGrams: latestWeight,
        sessionIds: sources,
      );
  if (attempts.isNotEmpty &&
      maps(attempts.first.exercise['sets']).any((s) => s['pain'] == true)) {
    return LoadGuide(
      'blocked',
      'لا اقتراح حمل الآن',
      'آخر تسجيل يتضمن ألمًا أو دوخة؛ لا تطبق زيادة أو تخفيفًا آليًا. أوقف التمرين عند الأعراض واطلب المساعدة المناسبة.',
      sessionIds: sources,
    );
  }
  final learningUntil = ex['learningUntil'] as String?;
  if (learningUntil != null && today.compareTo(learningUntil) < 0) {
    final age = now.millisecondsSinceEpoch - (plan?['acceptedAt'] as int? ?? 0);
    final freshManual =
        plan?['origin'] == 'manual' &&
        age >= 0 &&
        age <= const Duration(days: 21).inMilliseconds;
    return LoadGuide(
      'learn',
      latestWeight == null && plan == null
          ? 'لم يسجل وزن'
          : 'مرحلة التعلم والتأقلم',
      'حتى $learningUntil: اختر حملًا يترك 3–4 عدات ممكنة بأداء سليم. لا زيادة مقترحة في هذه المرحلة، ويمكنك تخفيف الحمل أو الإضافات عند التعب. لا نقدر البداية من وزن الجسم أو العمر.',
      startingGrams: freshManual ? (plan?['grams'] as int?) : latestWeight,
      previousGrams: latestWeight,
      sessionIds: sources,
    );
  }
  final latestAt = attempts.isEmpty
      ? 0
      : (attempts.first.session['endedAt'] as int? ??
            attempts.first.session['startedAt'] as int? ??
            0);
  final manualAge =
      now.millisecondsSinceEpoch - (plan?['acceptedAt'] as int? ?? 0);
  final manualFresh =
      plan?['origin'] == 'manual' &&
      manualAge >= 0 &&
      manualAge <= const Duration(days: 21).inMilliseconds;
  final latestDate = attempts.isEmpty
      ? null
      : DateTime.parse(attempts.first.session['localDate'] as String);
  final gap = latestDate == null
      ? null
      : DateTime(now.year, now.month, now.day).difference(latestDate).inDays;
  if ((gap != null && gap > 21 && !manualFresh) ||
      (attempts.isEmpty && plan != null && !manualFresh)) {
    return LoadGuide(
      'review',
      'راجع حمل البداية',
      'الحمل المحفوظ قديم أو لم يعد له سجل صالح؛ راجع وزن البداية قبل تعبئته من جديد.',
      sessionIds: sources,
    );
  }
  final planHistoryUnchanged =
      plan?['origin'] == 'manual' ||
      (plan != null &&
          plan['basedOnFingerprint'] ==
              loadHistoryStamp(
                ex,
                sessions,
                List<String>.from(plan['basedOn'] as List? ?? []),
              ));
  final planMatchesTarget =
      plan != null &&
      plan['targetSets'] == ex['targetSets'] &&
      plan['min'] == ex['min'] &&
      plan['max'] == ex['max'];
  if (planMatchesTarget &&
      planHistoryUnchanged &&
      (plan['acceptedAt'] as int? ?? 0) >= latestAt &&
      (attempts.isEmpty ||
          plan['origin'] == 'manual' ||
          (plan['basedOn'] as List? ?? []).contains(
            attempts.first.session['id'],
          ))) {
    return LoadGuide(
      'hold',
      'الحمل الذي اعتمدته',
      'استعمل ${kg(plan['grams'])} كجم كمسودة، ثم سجل الأداء الفعلي. لن تتكرر الزيادة من الحصص نفسها.',
      startingGrams: plan['grams'] as int,
      previousGrams: latestWeight,
      sessionIds: sources,
    );
  }
  if (attempts.isEmpty) {
    final initial = ex['plannedGrams'] as int?;
    return LoadGuide(
      'start',
      'حدد نقطة البداية',
      initial == null
          ? 'لا نخمن وزن البداية من عمرك أو وزن جسمك. أدخل حملًا يمكنك التحكم به، وحدد أصغر زيادة متاحة.'
          : 'هذا حمل محفوظ في خطتك. سجّل أداءك الفعلي لبناء اقتراح خاص بهذا التمرين والجهاز.',
      startingGrams: initial,
    );
  }
  final latest = attempts.first;
  if (latest.session['status'] != 'completed') {
    return hold('الحصة الأخيرة جزئية. أكمل حصة كاملة قبل أي اقتراح تغيير.');
  }
  if (latest.work.length != ex['targetSets'] ||
      latest.exercise['min'] != ex['min'] ||
      latest.exercise['max'] != ex['max'] ||
      latest.exercise['targetSets'] != ex['targetSets']) {
    return hold(
      'تغيّر هدف العدات أو عدد المجموعات؛ يلزم سجل مكتمل بالهدف الحالي.',
      kind: 'review',
    );
  }
  if (uniform(latest.work) == null) {
    return hold(
      'الأوزان مختلطة أو بعض المجموعات غير مؤكدة؛ لا يوجد حمل موحد يمكن تغييره.',
    );
  }
  if (ex['templateId'] == pplTemplate) {
    final work = latest.work;
    if (work.any(
      (s) => s['poorForm'] == true || s['fatigue'] == true || s['rir'] == 0,
    )) {
      return hold(
        'راجع الأداء وخذ وقتًا إضافيًا للاستشفاء. لا ترفع الحمل مع الإجهاد.',
        kind: 'review',
      );
    }
    final fields = ex['mode'] == 'separate' ? ['right', 'left'] : ['value'];
    if (work.any((s) => fields.any((k) => s[k] < ex['min']))) {
      return hold(
        'أقل من الحد الأدنى. راجع الأداء وخفّض الوزن عند الحاجة.',
        kind: 'review',
      );
    }
    if (!work.every((s) => fields.every((k) => s[k] >= ex['max']))) {
      return hold('حافظ على الوزن وحاول تحسين العدات.');
    }
    if (work.any((s) => s['rir'] == null || s['rir'] < 2)) {
      return hold(
        'تأكد من جودة الحركة وسجّل عدتين على الأقل في الاحتياط قبل اقتراح الزيادة.',
      );
    }
    final step = plan?['stepGrams'] as int? ?? ex['stepGrams'] as int?;
    if (step == null || step <= 0) {
      return hold('بلغت أعلى النطاق. حدّد أصغر زيادة متاحة لهذا الجهاز أولًا.');
    }
    final base = uniform(work)!;
    if (base + step > (plan?['maxGrams'] ?? 2000000)) {
      return hold('الاقتراح يتجاوز حد الجهاز.');
    }
    return LoadGuide(
      'increase',
      'يمكنك تجربة زيادة الوزن في الحصة القادمة',
      'أتممت مجموعات العمل عند أعلى النطاق. اقبل درجة واحدة فقط إذا كان الأداء سليمًا وكنت مستعدًا.',
      candidateGrams: base + step,
      startingGrams: base,
      previousGrams: base,
      sessionIds: [latest.session['id']],
    );
  }
  if (attempts.length < 2) {
    return hold(
      'هذه نقطة بداية واحدة. نحتاج حصتين مكتملتين قابلتين للمقارنة قبل اقتراح تغيير.',
    );
  }
  final previous = attempts[1];
  if (DateTime(now.year, now.month, now.day)
          .difference(DateTime.parse(previous.session['localDate'] as String))
          .inDays >
      21) {
    return hold('يلزم سجل حصتين حديثتين؛ التسجيل الأقدم تجاوز 21 يومًا.');
  }
  if (previous.session['localDate'] == latest.session['localDate']) {
    return hold(
      'الحصتان في اليوم نفسه؛ انتظر تسجيلًا قابلًا للمقارنة في يوم تدريب آخر.',
    );
  }
  if (previous.session['status'] != 'completed' ||
      previous.work.length != ex['targetSets'] ||
      previous.exercise['targetSets'] != ex['targetSets'] ||
      previous.exercise['min'] != ex['min'] ||
      previous.exercise['max'] != ex['max']) {
    return hold('يلزم إتمام آخر حصتين بنفس عدد المجموعات وهدف العدات.');
  }
  final baseline = uniform(latest.work)!;
  if (uniform(previous.work) != baseline) {
    return hold('ثبت الحمل في حصتين متتاليتين قبل تغيير جديد.');
  }
  final work = [...latest.work, ...previous.work];
  if (work.any((s) => s['pain'] == true)) {
    return hold(
      'يوجد تسجيل أعراض في آخر حصتين؛ لا زيادة مقترحة.',
      kind: 'review',
    );
  }
  if (work.any((s) => s['rir'] == null)) {
    return hold('العدات المتبقية (RIR) غير مسجلة لكل المجموعات؛ لا نفترضها.');
  }
  final step = plan?['stepGrams'] as int? ?? ex['stepGrams'] as int?;
  if (step == null || step <= 0) {
    return hold('حدد أصغر زيادة فعلية متاحة على جهازك أو الدامبل.');
  }
  final fields = ex['mode'] == 'separate' ? ['right', 'left'] : ['value'];
  final canIncrease = work.every(
    (s) =>
        (s['rir'] as num) >= 2 &&
        fields.every((f) => (s[f] as num? ?? 0) >= (ex['max'] as num)),
  );
  bool struggled(List<Json> sets) => sets.any(
    (s) =>
        (s['rir'] as num) <= 1 &&
        fields.any((f) => (s[f] as num? ?? 0) < (ex['min'] as num)),
  );
  final canReduce = struggled(latest.work) && struggled(previous.work);
  if (!canIncrease && !canReduce) {
    return hold(
      'استمر بالحمل الحالي وحسّن العدات داخل النطاق. التغيير ليس مطلوبًا في كل حصة.',
    );
  }
  if (step * 10 > baseline) {
    return hold(
      'أصغر تغيير متاح أكبر من 10٪ من الحمل الحالي؛ يلزم قرار يدوي بدل قفزة آلية.',
      kind: 'review',
    );
  }
  final candidate = canIncrease ? baseline + step : baseline - step;
  final maximum = plan?['maxGrams'] as int? ?? 2000000;
  if (candidate <= 0 || candidate > maximum) {
    return hold('الاقتراح خارج الحد الذي حددته للحمل.');
  }
  return LoadGuide(
    canIncrease ? 'increase' : 'reduce',
    canIncrease ? 'زيادة قابلة للمراجعة' : 'تخفيف قابل للمراجعة',
    canIncrease
        ? 'آخر حصتين مكتملتان بالحمل نفسه، وكل العدات عند الحد الأعلى مع عدتين متبقيتين على الأقل. راجع جاهزيتك قبل القبول.'
        : 'تعذر بلوغ أقل العدات مع جهد مرتفع في حصتين مكتملتين. يمكنك مراجعة تخفيف درجة واحدة، دون تغيير صامت.',
    startingGrams: baseline,
    candidateGrams: candidate,
    previousGrams: baseline,
    sessionIds: sources,
  );
}
