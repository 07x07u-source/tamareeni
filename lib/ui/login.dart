import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../features/archive/archive_store.dart';
import '../features/cloud/cloud_service.dart';

class LoginScreen extends StatefulWidget {
  final CloudService service;
  const LoginScreen(this.service, {super.key});
  @override
  State<LoginScreen> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  final code = TextEditingController();
  Timer? timer;
  int seconds = 0;
  bool sent = false, busy = false;
  String? error;
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) error = cloudError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() => run(() async {
    await widget.service.sendCode();
    if (!mounted) return;
    sent = true;
    seconds = 60;
    code.clear();
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => seconds--);
      if (seconds == 0) t.cancel();
    });
  });
  @override
  void dispose() {
    timer?.cancel();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Image.asset(
                        'assets/editorial/training-v1.jpg',
                        height: 180,
                        width: 420,
                        fit: BoxFit.cover,
                        errorBuilder: (_, e, s) => Icon(
                          Icons.fitness_center_rounded,
                          size: 72,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      'تماريني',
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'سجلك الخاص. تقدمك محفوظ.',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 24),
                    const Text('الحساب المسموح'),
                    const SizedBox(height: 6),
                    const SelectableText(
                      privateAccountEmail,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (!widget.service.initialized)
                      const LinearProgressIndicator()
                    else if (!widget.service.configured)
                      const Text(
                        'تعذر تهيئة الربط الآمن. ثبّت النسخة المرتبطة بالمشروع.',
                      )
                    else ...[
                      if (sent) ...[
                        const Text(
                          'أرسلنا رمزًا إلى بريدك. راجع الرسائل غير المرغوبة أيضًا.',
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('login-code'),
                          controller: code,
                          enabled: !busy,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(10),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'رمز التحقق',
                          ),
                          onSubmitted: (_) =>
                              run(() => widget.service.verifyCode(code.text)),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: busy
                                ? null
                                : () => run(
                                    () => widget.service.verifyCode(code.text),
                                  ),
                            child: Text(busy ? 'جارٍ التحقق…' : 'دخول آمن'),
                          ),
                        ),
                        Center(
                          child: TextButton(
                            onPressed: busy || seconds > 0 ? null : send,
                            child: Text(
                              seconds > 0
                                  ? 'إعادة الإرسال بعد $seconds ثانية'
                                  : 'إرسال رمز جديد',
                            ),
                          ),
                        ),
                      ] else
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: busy ? null : send,
                            icon: const Icon(Icons.mail_outline_rounded),
                            label: Text(
                              busy ? 'جارٍ الإرسال…' : 'إرسال رمز الدخول',
                            ),
                          ),
                        ),
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(error!, style: TextStyle(color: c.error)),
                      ),
                    const SizedBox(height: 20),
                    Text(
                      'بعد أول دخول، يمكنك متابعة التمرين دون إنترنت. تُؤرشف التغييرات والصور تلقائيًا عند توفر الاتصال.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
