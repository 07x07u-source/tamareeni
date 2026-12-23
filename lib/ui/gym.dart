import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../core/model.dart';
import 'common.dart';

Future<void> showGymControls(
  BuildContext context,
  WidgetRef ref,
  Json session,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (c) {
    final gym = ref.read(gymProvider);
    final ios = Theme.of(c).platform == TargetPlatform.iOS;
    return ListenableBuilder(
      listenable: gym,
      builder: (c, _) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewPaddingOf(c).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_outline_rounded),
                const SizedBox(width: 12),
                Text('وضع النادي', style: Theme.of(c).textTheme.titleLarge),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              ios
                  ? (gym.pinned
                        ? 'الوصول الموجّه مفعّل.'
                        : 'فعّل «الوصول الموجّه» من الإعدادات ← تسهيلات الاستخدام. اضغط الزر الجانبي أو زر الشاشة الرئيسية ثلاث مرات واختر «بدء».')
                  : gym.pinned
                  ? 'التطبيق مثبّت حتى تنهي الحصة.'
                  : gym.pending
                  ? 'وافق على طلب تثبيت الشاشة في Android.'
                  : 'ثبّت التطبيق لتجنب الخروج منه بالخطأ أثناء حصتك. يبقى التنقل والموسيقى داخل تماريني متاحين.',
            ),
            const SizedBox(height: 12),
            Text(
              ios
                  ? 'ينهي زر إيقاف وضع النادي تثبيت الشاشة داخل تماريني فقط. لإنهاء الوصول الموجّه استخدم اختصار الجهاز ورمزك ثم «إنهاء».'
                  : 'يُفك التثبيت عند إنهاء الحصة. يمكنك الخروج اضطراريًا أو استخدام طريقة إلغاء التثبيت التي يعرضها Android. ربط حساب موسيقى أو فتح تطبيق خارجي يكون قبل التثبيت.',
            ),
            if (gym.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(gym.error!),
              ),
            const SizedBox(height: 20),
            if (!gym.enabled && active(session))
              AsyncButton(
                label: ios ? 'متابعة حالة الوصول الموجّه' : 'تفعيل وضع النادي',
                icon: Icons.lock_outline,
                onPressed: () async {
                  await gym.enable(session['id'] as String);
                  if (c.mounted) Navigator.pop(c);
                },
              ),
            if (gym.enabled)
              AsyncButton(
                label: ios
                    ? 'إيقاف متابعة وضع النادي'
                    : gym.pending
                    ? 'إلغاء طلب التثبيت'
                    : 'خروج اضطراري',
                icon: Icons.lock_open_rounded,
                onPressed: () async {
                  if (!await confirm(
                    c,
                    'إيقاف وضع النادي',
                    ios ? 'ستبقى قيود الوصول الموجّه حتى تنهيها من الجهاز.' : 'نتائجك محفوظة كما هي. ستستطيع مغادرة التطبيق قبل إنهاء الحصة.',
                    action: ios ? 'إيقاف المتابعة' : 'فك التثبيت',
                  )) {
                    return;
                  }
                  await gym.stop();
                  if (c.mounted) Navigator.pop(c);
                },
              ),
          ],
        ),
      ),
    );
  },
);

class GymBanner extends ConsumerWidget {
  final VoidCallback onSession;
  const GymBanner({super.key, required this.onSession});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gym = ref.watch(gymProvider);
    return ListenableBuilder(
      listenable: gym,
      builder: (c, _) => !gym.enabled
          ? const SizedBox.shrink()
          : Material(
              color: Theme.of(c).colorScheme.primaryContainer,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 2,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          gym.error ??
                              (gym.pinned
                                  ? 'وضع النادي مفعّل'
                                  : Theme.of(c).platform == TargetPlatform.iOS
                                  ? 'بانتظار الوصول الموجّه'
                                  : 'بانتظار تثبيت Android'),
                          style: Theme.of(c).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: onSession,
                        child: const Text('الحصة'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
