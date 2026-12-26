import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/cupertino.dart' show CupertinoPage;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../ui/common.dart';
import '../ui/cloud.dart';
import '../ui/login.dart';
import '../features/archive/archive_worker.dart';
import '../core/platform.dart';
import '../ui/daily_tasks.dart';
import '../ui/glass.dart';
import '../ui/home.dart';
import '../ui/training_report.dart';
import '../ui/ppl.dart';
import '../ui/load_guidance.dart';
import '../ui/music.dart';
import '../ui/nutrition.dart';
import '../ui/photo_journal.dart';
import '../ui/plans.dart';
import '../ui/profile.dart';
import '../ui/progress.dart';
import '../ui/session.dart';
import '../ui/equipment.dart';
import 'providers.dart';

class TamareeniApp extends ConsumerStatefulWidget {
  final bool testing;
  const TamareeniApp({super.key}) : testing = false;
  @visibleForTesting
  const TamareeniApp.forTesting({super.key})
    : testing = !(const bool.fromEnvironment('dart.vm.product'));
  @override
  ConsumerState<TamareeniApp> createState() => _AppState();
}

class _AppState extends ConsumerState<TamareeniApp>
    with WidgetsBindingObserver {
  StatefulNavigationShell? primaryNavigation;
  late final nutritionService = ref.read(nutritionServiceProvider);
  late final cloudService = ref.read(cloudProvider);
  bool servicesStarted = false;
  void startServices() {
    if (servicesStarted || !(widget.testing || cloudService.accessGranted)) {
      return;
    }
    servicesStarted = true;
    nutritionService.active = true;
    ref.read(restProvider).reconcile();
    ref.read(restProvider).scheduleReminders();
    nutritionService.refresh();
    ref.read(archiveProvider)?.start();
    if (!widget.testing) unawaited(scheduleArchive().catchError((Object _) {}));
  }

  // GoRouter can announce its initial location while the tree is building.
  // For user navigation, update the safe inset in the same frame as the route.
  void routeChanged() {
    final binding = WidgetsBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  Page<void> detailPage(GoRouterState state, Widget child) =>
      defaultTargetPlatform == TargetPlatform.iOS
      ? CupertinoPage<void>(key: state.pageKey, child: child)
      : CustomTransitionPage<void>(
          key: state.pageKey,
          child: child,
          transitionDuration: const Duration(milliseconds: 260),
          reverseTransitionDuration: const Duration(milliseconds: 200),
          transitionsBuilder: (c, animation, secondary, child) {
            if (MediaQuery.disableAnimationsOf(c)) return child;
            final curve = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            return FadeTransition(
              opacity: curve,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(-.045, 0),
                  end: Offset.zero,
                ).animate(curve),
                child: child,
              ),
            );
          },
        );
  late final router = GoRouter(
    routes: [
      GoRoute(
        path: '/equipment',
        pageBuilder: (c, s) => detailPage(s, const EquipmentScreen()),
      ),
      GoRoute(
        path: '/equipment/:id',
        pageBuilder: (c, s) => detailPage(
          s,
          EquipmentDetailScreen(
            s.pathParameters['id']!,
            exerciseId: s.uri.queryParameters['exercise'],
          ),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (c, s, navigation) => ListenableBuilder(
          listenable: ref.read(gymProvider),
          builder: (c, _) {
            primaryNavigation = navigation;
            return GlassShell(
              index: navigation.currentIndex,
              onSelected: (i) {
                if (i != navigation.currentIndex) navigation.goBranch(i);
              },
              preventExit: ref.read(gymProvider).enabled,
              externalNavigation: true,
              child: navigation,
            );
          },
        ),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/', builder: (c, s) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/plans', builder: (c, s) => const PlansScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/nutrition',
                builder: (c, s) => const NutritionScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/progress',
                builder: (c, s) => const ProgressScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (c, s) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/recovery',
        pageBuilder: (c, s) => detailPage(s, const RecoveryPage()),
      ),
      GoRoute(
        path: '/training-report',
        pageBuilder: (c, s) => detailPage(s, const TrainingReport()),
      ),
      GoRoute(
        path: '/ramp',
        pageBuilder: (c, s) => detailPage(s, const RampPage()),
      ),
      GoRoute(
        path: '/history',
        pageBuilder: (c, s) => detailPage(s, const HistoryScreen()),
      ),
      GoRoute(
        path: '/nutrition/meal/:id',
        pageBuilder: (c, s) =>
            detailPage(s, NutritionMealScreen(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/nutrition/library',
        pageBuilder: (c, s) => detailPage(
          s,
          NutritionLibraryScreen(
            replace: s.uri.queryParameters['replace'],
            date: s.uri.queryParameters['date'],
          ),
        ),
      ),
      GoRoute(
        path: '/nutrition/recipe/:id',
        pageBuilder: (c, s) =>
            detailPage(s, NutritionRecipeScreen(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/nutrition/water',
        pageBuilder: (c, s) => detailPage(
          s,
          NutritionWaterScreen(date: s.uri.queryParameters['date']),
        ),
      ),
      GoRoute(
        path: '/nutrition/week',
        pageBuilder: (c, s) => detailPage(s, const NutritionWeekScreen()),
      ),
      GoRoute(
        path: '/nutrition/shopping',
        pageBuilder: (c, s) => detailPage(s, const NutritionShoppingScreen()),
      ),
      GoRoute(
        path: '/nutrition/settings',
        pageBuilder: (c, s) => detailPage(s, const NutritionSettingsScreen()),
      ),
      GoRoute(
        path: '/nutrition/notifications',
        pageBuilder: (c, s) =>
            detailPage(s, const NutritionNotificationsScreen()),
      ),
      GoRoute(
        path: '/nutrition/review',
        pageBuilder: (c, s) => detailPage(s, const NutritionReviewScreen()),
      ),
      GoRoute(
        path: '/nutrition/product',
        pageBuilder: (c, s) => detailPage(s, const NutritionProductScreen()),
      ),
      GoRoute(
        path: '/day/:id',
        pageBuilder: (c, s) =>
            detailPage(s, DayScreen(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/exercise/:id',
        pageBuilder: (c, s) =>
            detailPage(s, ExerciseScreen(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/session/:id',
        pageBuilder: (c, s) =>
            detailPage(s, SessionScreen(id: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/library',
        pageBuilder: (c, s) => detailPage(s, const LibraryScreen()),
      ),
      GoRoute(
        path: '/muscles',
        builder: (c, s) =>
            MusclesScreen(exercise: s.uri.queryParameters['exercise']),
      ),
      GoRoute(
        path: '/music',
        pageBuilder: (c, s) => detailPage(s, const MusicScreen()),
      ),
      GoRoute(
        path: '/tasks',
        pageBuilder: (c, s) => detailPage(s, const DailyTasksScreen()),
      ),
      GoRoute(
        path: '/loads',
        pageBuilder: (c, s) => detailPage(s, const LoadPlansScreen()),
      ),
      GoRoute(
        path: '/photos',
        pageBuilder: (c, s) => detailPage(s, const PhotoJournalScreen()),
      ),
      GoRoute(path: '/backup', builder: (c, s) => const BackupScreen()),
      GoRoute(
        path: '/cloud',
        pageBuilder: (c, s) => detailPage(s, const CloudScreen()),
      ),
      GoRoute(path: '/setup', builder: (c, s) => const SetupScreen()),
      GoRoute(path: '/reminders', builder: (c, s) => const RemindersScreen()),
    ],
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    router.routerDelegate.addListener(routeChanged);
    nutritionService.addListener(nutritionChanged);
    startServices();
    cloudService.addListener(cloudChanged);
    unawaited(cloudService.initialize().catchError((Object _) {}));
  }

  void cloudChanged() {
    if (cloudService.accessGranted) {
      startServices();
      unawaited(ref.read(archiveProvider)?.sync());
    } else if (!widget.testing && servicesStarted) {
      servicesStarted = false;
      nutritionService.active = false;
      unawaited(ref.read(musicProvider).close());
      unawaited(ref.read(gymProvider).stop());
      unawaited(AndroidBridge().privacyLock());
    }
    if (!cloudService.openAccount) return;
    cloudService.openAccount = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          router
                  .routerDelegate
                  .currentConfiguration
                  .lastOrNull
                  ?.matchedLocation !=
              '/cloud') {
        router.push('/cloud');
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void nutritionChanged() {
    final service = ref.read(nutritionServiceProvider);
    final route = service.launchRoute;
    if (route != null) {
      service.launchRoute = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !servicesStarted) return;
        if ([
          '/',
          '/plans',
          '/nutrition',
          '/progress',
          '/profile',
        ].contains(route)) {
          router.go(route);
        } else {
          router.push(route);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (widget.testing || cloudService.accessGranted)) {
      ref.read(calendarPulseProvider.notifier).refresh();
      ref.read(restProvider).reconcile();
      ref.read(repositoryProvider).ensureSchedules();
      ref.read(nutritionServiceProvider).refresh();
      unawaited(ref.read(archiveProvider)?.sync());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    router.routerDelegate.removeListener(routeChanged);
    nutritionService.removeListener(nutritionChanged);
    cloudService.removeListener(cloudChanged);
    router.dispose();
    super.dispose();
  }

  ThemeData theme(bool dark) {
    final colors =
        ColorScheme.fromSeed(
          seedColor: lime,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: dark ? lime : const Color(0xFF3D5700),
          onPrimary: dark ? const Color(0xFF182000) : Colors.white,
          surface: dark ? const Color(0xFF0E0F12) : const Color(0xFFF3F4F7),
          surfaceContainer: dark ? const Color(0xFF1A1C21) : Colors.white,
          surfaceContainerHighest: dark
              ? const Color(0xFF2A2D34)
              : const Color(0xFFE8EAEF),
          outlineVariant: dark
              ? const Color(0xFF3A3D45)
              : const Color(0xFFDADDE3),
          onSurface: dark ? const Color(0xFFF0F2F6) : const Color(0xFF181A20),
          onSurfaceVariant: dark
              ? const Color(0xFFADB1BB)
              : const Color(0xFF5B606A),
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamily: 'Cairo',
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: colors.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.surfaceContainerHighest,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Cairo', fontSize: 12, color: colors.onSurface),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerHighest.withValues(
          alpha: dark ? .4 : .35,
        ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        labelStyle: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(100),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.onSurfaceVariant,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: colors.onSurface,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          height: 1.5,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: colors.onSurfaceVariant,
          fontSize: 12,
          height: 1.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceContainer,
        selectedColor: colors.primary.withValues(alpha: .12),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          color: colors.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: colors.outlineVariant),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        showCheckmark: false,
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant.withValues(alpha: .5),
        thickness: .7,
        space: 24,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        collapsedShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        backgroundColor: colors.surfaceContainer,
        collapsedBackgroundColor: colors.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        iconColor: colors.onSurfaceVariant,
        collapsedIconColor: colors.onSurfaceVariant,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: colors.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: colors.onSurfaceVariant,
          fontSize: 14,
          height: 1.6,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark
            ? const Color(0xFF343740)
            : const Color(0xFF20232A),
        contentTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          color: Colors.white,
          fontSize: 14,
          height: 1.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        elevation: 4,
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: const StadiumBorder(),
          side: BorderSide(color: colors.outlineVariant),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceContainer,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
      ),
      textTheme: const TextTheme(
        bodyMedium: TextStyle(fontSize: 14, height: 1.55),
        bodySmall: TextStyle(fontSize: 12, height: 1.55),
        titleMedium: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          height: 1.45,
        ),
        headlineSmall: TextStyle(
          fontSize: 25,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(dataProvider).asData?.value.settings ?? {};
    arabicNumerals = settings['arabicNumbers'] == true;
    return MaterialApp.router(
      title: 'تماريني',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: theme(false),
      darkTheme: theme(true),
      themeMode: switch (settings['theme']) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      },
      themeAnimationDuration: settings['reduced'] == true
          ? Duration.zero
          : const Duration(milliseconds: 150),
      routerConfig: router,
      builder: (context, child) => ListenableBuilder(
        listenable: Listenable.merge([nutritionService, cloudService]),
        builder: (context, _) {
          if (!widget.testing && !cloudService.accessGranted) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: Overlay.wrap(child: LoginScreen(cloudService)),
            );
          }
          final media = MediaQuery.of(context);
          final inset = ref.read(nutritionServiceProvider).navigationInset;
          final paths = ['/', '/plans', '/nutrition', '/progress', '/profile'];
          final index = paths.indexOf(
            router
                    .routerDelegate
                    .currentConfiguration
                    .lastOrNull
                    ?.matchedLocation ??
                '/',
          );
          return Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: media.copyWith(
                padding: inset == null
                    ? media.padding
                    : media.padding.copyWith(bottom: inset),
                viewPadding: inset == null
                    ? media.viewPadding
                    : media.viewPadding.copyWith(bottom: inset),
                highContrast: media.highContrast || settings['opaque'] == true,
                disableAnimations:
                    settings['reduced'] == true ||
                    MediaQuery.of(context).disableAnimations,
              ),
              child: Overlay.wrap(
                child: TrainingSurface(
                  navigation: index < 0
                      ? null
                      : TamareeniNav(
                          index: index,
                          onSelected: (i) {
                            if (primaryNavigation != null) {
                              primaryNavigation!.goBranch(i);
                            } else {
                              router.go(paths[i]);
                            }
                          },
                        ),
                  onMusic: () => router.push('/music'),
                  onSession: () {
                    final id = ref.read(gymProvider).sessionId;
                    if (id != null) router.go('/session/$id');
                  },
                  child: child!,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
