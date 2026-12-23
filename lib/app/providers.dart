import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform.dart';
import '../data/repository.dart';
import '../features/backup/backup_service.dart';
import '../features/cloud/cloud_service.dart';
import '../features/archive/archive_sync.dart';
import '../features/gym/gym_service.dart';
import '../features/music/music_player.dart';
import '../features/music/music_service.dart';
import '../features/nutrition/nutrition_repository.dart';
import '../features/nutrition/nutrition_service.dart';
import '../features/session/rest_service.dart';

final repositoryProvider = Provider<Repository>(
  (ref) => throw UnimplementedError(),
);
final rootProvider = Provider<Directory>((ref) => throw UnimplementedError());
final dataProvider = StreamProvider<AppData>(
  (ref) => ref.watch(repositoryProvider).watch(),
);
final bridgeProvider = Provider((ref) => AndroidBridge());
final musicPlayerFactoryProvider = Provider<MusicPlayer Function()>(
  (ref) => OfficialMusicPlayer.new,
);
final musicProvider = Provider((ref) {
  final service = MusicService(ref.watch(musicPlayerFactoryProvider));
  ref.onDispose(service.dispose);
  return service;
});
final gymProvider = Provider((ref) {
  final service = GymService(
    ref.watch(repositoryProvider),
    ref.watch(bridgeProvider),
  );
  ref.onDispose(service.dispose);
  unawaited(service.restore());
  return service;
});
final calendarPulseProvider = NotifierProvider<CalendarPulse, int>(
  CalendarPulse.new,
);

class CalendarPulse extends Notifier<int> {
  @override
  int build() {
    final timer = Timer.periodic(const Duration(minutes: 1), (_) => refresh());
    ref.onDispose(timer.cancel);
    return 0;
  }

  void refresh() => state++;
}

final restProvider = Provider(
  (ref) =>
      RestService(ref.watch(repositoryProvider), ref.watch(bridgeProvider)),
);
final backupProvider = Provider(
  (ref) =>
      BackupService(ref.watch(repositoryProvider), ref.watch(rootProvider)),
);
final cloudProvider = Provider((ref) {
  final service = CloudService(ref.watch(backupProvider));
  ref.onDispose(service.dispose);
  return service;
});
final archiveProvider = Provider<ArchiveSync?>((ref) {
  final store = ref.watch(repositoryProvider).archive;
  if (store == null) return null;
  final service = ArchiveSync(store, ref.watch(cloudProvider));
  ref.onDispose(service.dispose);
  return service;
});
final nutritionRepositoryProvider = Provider(
  (ref) => NutritionRepository(ref.watch(repositoryProvider)),
);
final nutritionServiceProvider = Provider((ref) {
  final service = NutritionService(
    ref.watch(repositoryProvider),
    ref.watch(rootProvider),
    active: false,
  );
  ref.onDispose(service.dispose);
  return service;
});
