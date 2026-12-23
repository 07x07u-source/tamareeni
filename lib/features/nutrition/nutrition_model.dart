import '../../core/model.dart';

const nutrientKeys = ['kcal', 'protein_g', 'carbs_g', 'fat_g', 'fiber_g'];
const coreNutrientKeys = ['kcal', 'protein_g', 'carbs_g', 'fat_g'];
const mealSlots = ['breakfast', 'home_shake', 'lunch', 'fruit_snack', 'dinner'];
const mealNames = {
  'breakfast': 'الفطور',
  'home_shake': 'المشروب المنزلي',
  'lunch': 'الغداء',
  'fruit_snack': 'سناك الفاكهة',
  'dinner': 'العشاء',
};

// Exact rational arithmetic. Source calories remain independent of 4/4/9.
class Q implements Comparable<Q> {
  final BigInt n, d;
  Q._(this.n, this.d);
  factory Q(BigInt n, [BigInt? divisor]) {
    var d = divisor ?? BigInt.one;
    if (d == BigInt.zero) throw const FormatException('مقام غير صالح.');
    if (d.isNegative) {
      n = -n;
      d = -d;
    }
    final g = n.gcd(d);
    return Q._(n ~/ g, d ~/ g);
  }
  static final zero = Q(BigInt.zero), one = Q(BigInt.one);
  factory Q.parse(dynamic value) {
    if (value is Q) return value;
    if (value is Map) {
      return Q(
        BigInt.parse(value['n'] as String),
        BigInt.parse(value['d'] as String),
      );
    }
    var text = value.toString().trim();
    for (var i = 0; i < 10; i++) {
      text = text
          .replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i')
          .replaceAll('۰۱۲۳۴۵۶۷۸۹'[i], '$i');
    }
    text = text.replaceAll('٫', '.').replaceAll(',', '.');
    if (text.startsWith('.')) text = '0$text';
    if (!RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(text)) {
      throw const FormatException('أدخل رقمًا عشريًا صالحًا.');
    }
    final parts = text.split('.');
    final scale = parts.length == 2 ? parts[1].length : 0;
    if (scale > 12 || text.length > 40) {
      throw const FormatException('القيمة أدق أو أكبر من الحد المدعوم.');
    }
    return Q(
      BigInt.parse(text.replaceAll('.', '')),
      BigInt.from(10).pow(scale),
    );
  }
  static Q? input(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      return Q.parse(value);
    } catch (_) {
      return null;
    }
  }

  Q operator +(Q b) => Q(n * b.d + b.n * d, d * b.d);
  Q operator -(Q b) => Q(n * b.d - b.n * d, d * b.d);
  Q operator *(Q b) => Q(n * b.n, d * b.d);
  Q operator /(Q b) => Q(n * b.d, d * b.n);
  bool operator <(Q b) => compareTo(b) < 0;
  bool operator <=(Q b) => compareTo(b) <= 0;
  bool operator >(Q b) => compareTo(b) > 0;
  bool operator >=(Q b) => compareTo(b) >= 0;
  @override
  int compareTo(Q other) => (n * other.d).compareTo(other.n * d);
  @override
  bool operator ==(Object other) => other is Q && n == other.n && d == other.d;
  @override
  int get hashCode => Object.hash(n, d);
  Json toJson() => {'n': n.toString(), 'd': d.toString()};
  double get value => n.toDouble() / d.toDouble();
  String format([int digits = 1, bool trim = true]) {
    final base = BigInt.from(10).pow(digits);
    final scaled = n.abs() * base;
    var whole = scaled ~/ d;
    if ((scaled % d) * BigInt.two >= d) whole += BigInt.one;
    var text = whole.toString().padLeft(digits + 1, '0');
    if (digits > 0) {
      text =
          '${text.substring(0, text.length - digits)}.${text.substring(text.length - digits)}';
      if (trim) text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    return '${n.isNegative && whole != BigInt.zero ? '-' : ''}$text';
  }

  String get decimal {
    var test = d;
    var twos = 0, fives = 0;
    while (test % BigInt.two == BigInt.zero) {
      test ~/= BigInt.two;
      twos++;
    }
    while (test % BigInt.from(5) == BigInt.zero) {
      test ~/= BigInt.from(5);
      fives++;
    }
    if (test != BigInt.one) {
      throw const FormatException('هذه الكمية ليست عددًا عشريًا منتهيًا.');
    }
    return format(twos > fives ? twos : fives);
  }
}

class Nutrients {
  final Map<String, Q> known;
  final Set<String> unknown;
  Nutrients(this.known, [Set<String>? unknown]) : unknown = unknown ?? {};
  factory Nutrients.empty() =>
      Nutrients({for (final k in nutrientKeys) k: Q.zero});
  factory Nutrients.fromSnapshot(Json snapshot) => Nutrients({
    for (final k in nutrientKeys)
      k: Q.parse((snapshot['totals'] as Map? ?? {})[k] ?? '0'),
  }, Set<String>.from(snapshot['unknown'] as List? ?? []));
  Nutrients operator +(Nutrients b) => Nutrients(
    {for (final k in nutrientKeys) k: known[k]! + b.known[k]!},
    {...unknown, ...b.unknown},
  );
  bool get complete => coreNutrientKeys.every((k) => !unknown.contains(k));
  Q operator [](String key) => known[key] ?? Q.zero;
  Json get json => {for (final k in nutrientKeys) k: known[k]!.toJson()};
}

String foodStateLabel(String? value) => switch (value) {
  'dry' => 'جاف',
  'as_sold' => 'كما يباع',
  'ready_to_eat' => 'جاهز للأكل',
  'cooked_edible_no_shell' => 'مطبوخ دون القشر',
  'raw_peeled' => 'نيء دون القشر',
  'raw_edible_without_core' => 'الجزء المأكول دون القلب',
  'edible_pitted' => 'دون النوى',
  'cooked_drained_no_added_oil' => 'مطبوخ ومصفّى دون زيت',
  'boiled_peeled_no_added_oil' => 'مسلوق ومقشر دون زيت',
  'cooked_skinless_boneless_no_added_oil' => 'مطبوخ دون جلد أو عظم أو زيت',
  'cooked_90_percent_lean_no_added_oil' => 'مطبوخ، 90٪ قليل الدهن',
  'cooked_no_added_oil' => 'مطبوخ دون زيت',
  'raw_edible' => 'نيء، الجزء المأكول',
  'powder' => 'مسحوق',
  'prepared_label' => 'وفق ملصق المشروب المحضّر',
  _ => value ?? 'غير محدد',
};

Json recipeSnapshot(
  Json recipe,
  Map<String, Json> foods, {
  Q? scale,
  Map<String, Q?>? overrides,
}) {
  scale ??= Q.one;
  final lines = <Json>[];
  for (final ingredient in maps(recipe['ingredients'])) {
    final food = foods[ingredient['foodId']];
    if (food == null) throw const FormatException('مرجع مكوّن مفقود.');
    if (food['unit'] != ingredient['unit']) {
      throw const FormatException(
        'وحدة المكوّن لا تطابق مرجعه؛ لا نحول الغرام إلى ملليلتر.',
      );
    }
    final quantity =
        overrides != null && overrides.containsKey(ingredient['id'])
        ? overrides[ingredient['id']]
        : Q.parse(ingredient['quantity']) * scale;
    lines.add({
      'id': ingredient['id'],
      'foodId': food['id'],
      'quantity': quantity?.decimal,
      'unit': food['unit'],
      'note': ingredient['note'] ?? '',
      'food': copy(food),
    });
  }
  return recomputeSnapshot({
    'id': recipe['id'],
    'name': recipe['name'],
    'recipeVersion': recipe['version'],
    'slot': recipe['slot'],
    'servings': scale.decimal,
    'ingredients': lines,
    'steps': recipe['steps'] ?? [],
    'tools': recipe['tools'] ?? [],
    'preparation': recipe['preparation'] ?? '',
    'videos': recipe['videos'] ?? [],
    'mixingWaterOptional': recipe['mixingWaterOptional'] == true,
    'requiresMixConfirmation': recipe['requiresMixConfirmation'] == true,
  });
}

Json scaleSnapshot(Json snapshot, Q scale, {Map<String, Q?>? overrides}) {
  final result = copy(snapshot);
  result['servings'] = scale.decimal;
  for (final line in (result['ingredients'] as List).cast<Json>()) {
    final value = overrides != null && overrides.containsKey(line['id'])
        ? overrides[line['id']]
        : line['quantity'] == null
        ? null
        : Q.parse(line['quantity']) * scale;
    line['quantity'] = value?.decimal;
  }
  return recomputeSnapshot(result);
}

Json recomputeSnapshot(Json snapshot) {
  var nutrients = Nutrients.empty();
  for (final line in maps(snapshot['ingredients'])) {
    final food = Map<String, dynamic>.from(line['food'] as Map);
    final q = line['quantity'] == null ? null : Q.parse(line['quantity']);
    final basis = Q.parse(food['basis']);
    final values = Map<String, dynamic>.from(food['nutrients'] as Map);
    final known = <String, Q>{};
    final unknown = <String>{};
    for (final key in nutrientKeys) {
      if (q == Q.zero) {
        known[key] = Q.zero;
        continue;
      }
      if (q == null || values[key] == null) {
        known[key] = Q.zero;
        unknown.add(key);
      } else {
        known[key] = Q.parse(values[key]) * q / basis;
      }
    }
    nutrients = nutrients + Nutrients(known, unknown);
  }
  return {
    ...snapshot,
    'totals': nutrients.json,
    'unknown': nutrients.unknown.toList(),
    'display': {
      for (final k in nutrientKeys) k: nutrients[k].format(k == 'kcal' ? 0 : 1),
    },
    'complete': nutrients.complete,
  };
}

Nutrients sumNutrition(Iterable<Json> snapshots) => snapshots.fold(
  Nutrients.empty(),
  (total, s) => total + Nutrients.fromSnapshot(s),
);
Q consumedServings(String occurrenceId, List<Json> intakes) => intakes
    .where((r) => r['_deleted'] != true && r['occurrenceId'] == occurrenceId)
    .fold(Q.zero, (q, r) => q + Q.parse(r['servings']));
String mealStatus(Json occurrence, List<Json> intakes) {
  final amount = consumedServings(occurrence['id'] as String, intakes);
  if (amount >= Q.one) return 'full';
  if (amount > Q.zero) return 'partial';
  if (occurrence['skipped'] == true) return 'skipped';
  return occurrence['prepared'] == true ? 'prepared' : 'planned';
}

const mealStatusNames = {
  'planned': 'مخططة',
  'prepared': 'جرى تحضيرها',
  'partial': 'مسجلة جزئيًا',
  'full': 'مسجلة بالكامل',
  'skipped': 'متجاوزة',
};

List<Json> beverageContributions(Json intake) {
  final result = <Json>[];
  for (final line in maps((intake['snapshot'] as Map)['ingredients'])) {
    final food = line['food'] as Map;
    if (food['state'] == 'prepared_label' &&
        food['includedMilkMl'] != null &&
        line['quantity'] != null) {
      final ml =
          Q.parse(line['quantity']) *
          Q.parse(food['includedMilkMl']) /
          Q.parse(food['basis']);
      if (ml > Q.zero) {
        result.add({
          'id': 'fluid_${intake['id']}_${line['id']}_includedmilk',
          'localDate': intake['localDate'],
          'zone': intake['zone'],
          'atUtc': intake['atUtc'],
          'ml': ml.toJson(),
          'drink': 'milk',
          'sourceId': intake['id'],
          'source': 'food',
          'groupKey': intake['id'],
        });
      }
    }
    final kind = food['beverage'] ?? 'none';
    if (kind == 'none' ||
        line['unit'] != 'ml' ||
        line['quantity'] == null ||
        Q.parse(line['quantity']) <= Q.zero) {
      continue;
    }
    result.add({
      'id': 'fluid_${intake['id']}_${line['id']}',
      'localDate': intake['localDate'],
      'zone': intake['zone'],
      'atUtc': intake['atUtc'],
      'ml': line['quantity'],
      'drink': kind,
      'sourceId': intake['id'],
      'source': 'food',
      'groupKey': intake['id'],
    });
  }
  return result;
}
