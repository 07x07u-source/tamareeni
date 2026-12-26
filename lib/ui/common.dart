import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../core/model.dart';
import 'glass.dart';

const lime = Color(0xFFC8F554);
bool arabicNumerals = false;
String shown(String value) {
  if (!arabicNumerals) return value;
  return value.replaceAllMapped(
    RegExp('[0-9]'),
    (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)],
  );
}

const weekdays = [
  '',
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];
const stateNames = {
  'running': 'جارية',
  'paused': 'متوقفة مؤقتًا',
  'completed': 'مكتملة',
  'partial': 'منتهية جزئيًا',
  'cancelled': 'ملغاة',
  'planned': 'مخططة',
  'draft': 'مسودة',
  'skipped': 'متجاوزة',
};
const basisNames = {
  'machine': 'وزن الجهاز (كجم)',
  'total': 'إجمالي (كجم)',
  'perHand': 'كجم لكل يد',
  'body': 'وزن الجسم',
  'added': 'إضافي (كجم)',
  'assistance': 'مساعدة (كجم)',
};
String displayDate(String date) =>
    DateFormat('d MMMM y', 'ar').format(DateTime.parse(date));
String displayMonth(String date) =>
    DateFormat('MMMM y', 'ar').format(DateTime.parse(date));
String durationText(int seconds) =>
    '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
void message(BuildContext context, Object text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          18 + MediaQuery.paddingOf(context).bottom,
        ),
        content: Text(
          (text is PlatformException
                  ? text.message ?? 'تعذر تنفيذ الطلب على هذا الجهاز.'
                  : text.toString())
              .toString()
              .replaceFirst('FormatException: ', '')
              .replaceFirst('Bad state: ', ''),
        ),
      ),
    );
  }
}

Future<void> guard(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) message(context, e);
  }
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String content, {
  String action = 'تأكيد',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(content)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: Theme.of(context).colorScheme.outlineVariant
            .withValues(alpha: .45),
      ),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class PageList extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? bottom;
  final ScrollController? controller;
  const PageList({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.bottom,
    this.controller,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: MediaQuery.textScalerOf(context).scale(14) > 19 ? 92 : 64,
      title: Text(
        title,
        maxLines: 2,
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
      ),
      actions: actions,
    ),
    body: SafeArea(
      top: false,
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            controller: controller,
            scrollCacheExtent: Theme.of(context).platform == TargetPlatform.iOS
                ? const ScrollCacheExtent.pixels(0)
                : null,
            physics: const BouncingScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              18,
              8,
              18,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              for (final child in children)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: child,
                ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: bottom == null
        ? null
        : SafeArea(
            child: Padding(padding: const EdgeInsets.all(16), child: bottom),
          ),
  );
}

class Section extends StatelessWidget {
  final String title;
  final Widget? action;
  const Section(this.title, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
      ?action,
    ],
  );
}

class Empty extends StatelessWidget {
  final String text;
  final Widget? action;
  // A positional convenience widget; no state or keyed siblings.
  // ignore: use_key_in_widget_constructors
  const Empty([this.text = 'لا توجد بيانات بعد', this.action]);
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        ?action,
      ],
    ),
  );
}

class Metric extends StatelessWidget {
  final String label, value;
  const Metric(this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(
          shown(value),
          textDirection: TextDirection.ltr,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ],
    ),
  );
}

class FormFieldSpec {
  final String key, label;
  final String initial;
  final bool numeric;
  final bool required;
  final Map<String, String>? options;
  const FormFieldSpec(
    this.key,
    this.label, {
    this.initial = '',
    this.numeric = false,
    this.required = false,
    this.options,
  });
}

Future<Json?> editForm(
  BuildContext context,
  String title,
  List<FormFieldSpec> specs, {
  String save = 'حفظ',
}) async {
  final key = GlobalKey<FormState>();
  final controllers = {
    for (final s in specs) s.key: TextEditingController(text: s.initial),
  };
  final result = await showDialog<Json>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in specs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: s.options != null
                        ? DropdownButtonFormField<String>(
                            initialValue:
                                s.options!.containsKey(controllers[s.key]!.text)
                                ? controllers[s.key]!.text
                                : s.options!.keys.first,
                            isExpanded: true,
                            decoration: InputDecoration(labelText: s.label),
                            items: s.options!.entries
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e.key,
                                    child: Text(e.value),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => controllers[s.key]!.text = v!,
                          )
                        : TextFormField(
                            controller: controllers[s.key],
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            keyboardType: s.numeric
                                ? const TextInputType.numberWithOptions(
                                    decimal: true,
                                  )
                                : TextInputType.text,
                            textDirection: s.numeric ? TextDirection.ltr : null,
                            decoration: InputDecoration(labelText: s.label),
                            validator: (v) {
                              if (s.required && (v?.trim().isEmpty ?? true)) {
                                return 'هذا الحقل مطلوب';
                              }
                              if (s.numeric &&
                                  v!.isNotEmpty &&
                                  number(v) == null) {
                                return 'أدخل رقمًا صالحًا';
                              }
                              return null;
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('رجوع'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) {
              Navigator.pop(c, {
                for (final s in specs) s.key: controllers[s.key]!.text.trim(),
              });
            }
          },
          child: Text(save),
        ),
      ],
    ),
  );
  // Dialog route can animate after pop; dispose controllers after it leaves the tree.
  Future.delayed(const Duration(milliseconds: 400), () {
    for (final c in controllers.values) {
      c.dispose();
    }
  });
  return result;
}

String restText(Json e) => e['restMax'] is int && e['restMax'] > e['rest']
    ? '${e['rest']}–${e['restMax']}'
    : '${e['rest']}';
String targetText(Json e) =>
    '\u2066${e['targetSets']} × ${e['min']}–${e['max']}\u2069 ${e['unit'] == 'seconds' ? 'ثانية' : 'عدة'}${e['mode'] == 'separate' ? ' لكل جهة' : ''}';
String performance(Json s, Json e) =>
    s['leftGrams'] != null && e['mode'] == 'separate'
    ? 'يمين ${kg(s['grams'])} كجم × ${s['right'] ?? '—'} · يسار ${kg(s['leftGrams'])} كجم × ${s['left'] ?? '—'}'
    : '${e['load'] == 'body' ? 'وزن الجسم' : '${kg(s['grams'])} ${basisNames[e['load']] ?? 'كجم'}'} · ${e['mode'] == 'separate' ? 'يمين ${s['right'] ?? '—'} / يسار ${s['left'] ?? '—'}' : s['value'] ?? '—'} ${e['unit'] == 'seconds' ? 'ثانية' : 'عدة'}';

class AsyncButton extends StatefulWidget {
  final Future<void> Function() onPressed;
  final String label;
  final IconData? icon;
  const AsyncButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
  });
  @override
  State<AsyncButton> createState() => _AsyncButtonState();
}

class _AsyncButtonState extends State<AsyncButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => GlassAction(
    busy: busy,
    onPressed: busy
        ? null
        : () async {
            HapticFeedback.selectionClick();
            setState(() => busy = true);
            await guard(context, widget.onPressed);
            if (mounted) setState(() => busy = false);
          },
    icon: widget.icon ?? Icons.check,
    label: widget.label,
  );
}
