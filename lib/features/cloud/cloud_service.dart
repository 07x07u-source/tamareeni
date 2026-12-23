import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/model.dart';
import '../../data/repository.dart';
import '../backup/backup_service.dart';
import '../archive/archive_store.dart';
import 'cloud_config.dart';

const cloudBucket = 'tamareeni-backups';
const maxCloudBytes = 50 * 1024 * 1024;
const cloudAuthRedirect = 'com.yaser.tamareeni://auth-callback';
bool isCloudAuthCallback(Uri uri) =>
    uri.scheme == 'com.yaser.tamareeni' &&
    uri.host == 'auth-callback' &&
    uri.userInfo.isEmpty &&
    !uri.hasPort &&
    (uri.path.isEmpty || uri.path == '/') &&
    (uri.queryParameters.containsKey('code') ||
        uri.queryParameters.containsKey('error'));

class CloudBackup {
  final String id, owner, objectPath, checksum;
  final int bytes;
  final bool photos;
  final DateTime createdAt;
  const CloudBackup({
    required this.id,
    required this.owner,
    required this.objectPath,
    required this.checksum,
    required this.bytes,
    required this.photos,
    required this.createdAt,
  });

  factory CloudBackup.parse(Json row, String owner) {
    final id = row['id'];
    if (id is! String ||
        !RegExp(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
        ).hasMatch(id) ||
        row['user_id'] != owner ||
        row['object_path'] != '$owner/$id.tamareeni' ||
        row['sha256'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(row['sha256'] as String) ||
        row['byte_size'] is! int ||
        (row['byte_size'] as int) <= 0 ||
        (row['byte_size'] as int) > maxCloudBytes ||
        row['includes_photos'] is! bool ||
        row['format_version'] != 2 ||
        row['created_at'] is! String) {
      throw const FormatException('بيانات النسخة السحابية غير صالحة.');
    }
    final created = DateTime.tryParse(row['created_at'] as String);
    if (created == null) throw const FormatException('تاريخ النسخة غير صالح.');
    return CloudBackup(
      id: id,
      owner: owner,
      objectPath: row['object_path'] as String,
      checksum: row['sha256'] as String,
      bytes: row['byte_size'] as int,
      photos: row['includes_photos'] as bool,
      createdAt: created,
    );
  }
}

/// The local database stays authoritative. Every upload is a new immutable
/// snapshot; reading cloud metadata never merges or replaces local records.
class CloudService extends ChangeNotifier {
  final BackupService backup;
  final CloudConfig config;
  SupabaseClient? _client;
  StreamSubscription<AuthState>? _auth;
  Future<void>? _initializing;
  bool _disposed = false;
  bool openAccount = false;
  bool initialized = false;
  bool accessGranted = false;
  String? connectionError;
  CloudService(this.backup, {this.config = CloudConfig.build});
  @visibleForTesting
  CloudService.withClient(
    this.backup,
    this._client, {
    this.config = CloudConfig.build,
  });

  bool get configured => config.configured;
  String? get email => _client?.auth.currentUser?.email;
  bool get signedIn =>
      _client?.auth.currentSession != null &&
      email?.toLowerCase() == privateAccountEmail &&
      _client?.auth.currentUser?.emailConfirmedAt != null;
  SupabaseClient get client => signedIn
      ? _ready
      : (throw const CloudFailure('سجّل الدخول بالحساب المسموح أولًا.'));
  String get owner => _owner;

  Future<void> _acceptIdentity() async {
    if (signedIn) {
      await backup.repo.archive?.rememberVerifiedUser(
        _ready.auth.currentUser!.id,
        privateAccountEmail,
      );
      accessGranted = true;
    } else if (_client?.auth.currentUser != null) {
      accessGranted = false;
      await backup.repo.archive?.lock();
      await _ready.auth.signOut(scope: SignOutScope.local);
      throw const CloudFailure('الدخول متاح للبريد المحدد فقط.');
    }
    _changed();
  }

  Future<void> initialize() => _initializing ??= _initialize();
  Future<void> _initialize() async {
    if (!configured) {
      initialized = true;
      _changed();
      return;
    }
    accessGranted = await backup.repo.archive?.cachedUser() != null;
    try {
      if (_client == null) {
        final supabase = await Supabase.initialize(
          url: config.url,
          publishableKey: config.publishableKey,
          debug: false,
          authOptions: const FlutterAuthClientOptions(
            authFlowType: AuthFlowType.pkce,
            detectSessionInUri: false,
            detectSessionInUriPredicate: isCloudAuthCallback,
          ),
        );
        if (_disposed) return;
        _client = supabase.client;
      }
      await _auth?.cancel();
      _auth = _client!.auth.onAuthStateChange.listen(
        (state) async {
          try {
            if (state.event == AuthChangeEvent.signedOut) {
              accessGranted = false;
              await backup.repo.archive?.lock();
            } else if (state.session != null) {
              await _acceptIdentity();
              connectionError = null;
            }
          } catch (e) {
            connectionError = cloudError(e);
          }
          _changed();
        },
        onError: (Object error) {
          connectionError = cloudError(error);
          _changed();
        },
      );
      await _acceptIdentity();
      initialized = true;
      _changed();
    } catch (e) {
      _initializing = null;
      initialized = true;
      connectionError = cloudError(e);
      _changed();
      throw CloudFailure(connectionError!);
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  SupabaseClient get _ready =>
      _client ??
      (throw const CloudFailure('الربط السحابي غير مهيأ في هذه النسخة.'));
  String get _owner =>
      (signedIn ? _ready.auth.currentUser?.id : null) ??
      (throw const CloudFailure('سجّل الدخول أولًا.'));

  Future<void> sendSignInLink(String email) async {
    await initialize();
    final value = email.trim().toLowerCase();
    if (value != privateAccountEmail) {
      throw const CloudFailure('الدخول متاح للبريد المحدد فقط.');
    }
    connectionError = null;
    await _ready.auth.signInWithOtp(email: value);
  }

  Future<void> sendCode() => sendSignInLink(privateAccountEmail);

  Future<void> verifyCode(String code) async {
    await initialize();
    var token = code.trim().replaceAll(' ', '');
    for (var i = 0; i < 10; i++) {
      token = token
          .replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i')
          .replaceAll('۰۱۲۳۴۵۶۷۸۹'[i], '$i');
    }
    if (!RegExp(r'^\d{6,10}$').hasMatch(token)) {
      throw const CloudFailure('أدخل رمز التحقق كاملًا من البريد.');
    }
    await _ready.auth.verifyOTP(
      email: privateAccountEmail,
      token: token,
      type: OtpType.email,
    );
    await _acceptIdentity();
    if (!signedIn || !accessGranted) {
      throw const CloudFailure('لم يكتمل التحقق من البريد.');
    }
  }

  Future<void> signOut() async {
    accessGranted = false;
    await backup.repo.archive?.lock();
    _changed();
    await _ready.auth.signOut(scope: SignOutScope.local);
  }

  Future<List<CloudBackup>> list() async {
    final owner = _owner;
    final rows = await _ready
        .from('app_backups')
        .select(
          'id,user_id,object_path,sha256,byte_size,includes_photos,format_version,created_at',
        )
        .eq('user_id', owner)
        .order('created_at', ascending: false)
        .limit(30);
    _checkOwner(owner);
    return rows.map((r) => CloudBackup.parse(r, owner)).toList();
  }

  void _checkOwner(String owner) {
    if (!signedIn || _client?.auth.currentUser?.id != owner) {
      throw const CloudFailure('تغير الحساب أثناء العملية. أعد المحاولة.');
    }
  }

  Future<void> upload({required bool photos}) async {
    final owner = _owner;
    final file = await backup.export(type: 'full', photos: photos);
    try {
      final size = await file.length();
      if (size <= 0 || size > maxCloudBytes) {
        throw const CloudFailure(
          'حد النسخة السحابية 50 ميجابايت. جرّب دون الصور أو صدّر نسخة محلية.',
        );
      }
      final checksum = (await sha256.bind(file.openRead()).first).toString();
      final id = ids.v4();
      // Object identity matches the immutable metadata ID; no upsert can replace
      // another device's snapshot.
      final path = '$owner/$id.tamareeni';
      _checkOwner(owner);
      await _ready.storage
          .from(cloudBucket)
          .upload(
            path,
            file,
            fileOptions: const FileOptions(
              contentType: 'application/zip',
              upsert: false,
            ),
          );
      _checkOwner(owner);
      await _ready.from('app_backups').insert({
        'id': id,
        'user_id': owner,
        'object_path': path,
        'sha256': checksum,
        'byte_size': size,
        'includes_photos': photos,
        'format_version': 2,
      });
      _checkOwner(owner);
    } finally {
      // This specific export belongs to this upload; it is never a pre-restore
      // recovery copy or a user-selected file.
      if (await file.exists()) await file.delete();
    }
  }

  Future<BackupPreview> download(CloudBackup row) async {
    final owner = _owner;
    if (row.owner != owner || row.objectPath != '$owner/${row.id}.tamareeni') {
      throw const CloudFailure('هذه النسخة تخص حسابًا آخر.');
    }
    final bytes = await _ready.storage
        .from(cloudBucket)
        .download(row.objectPath);
    _checkOwner(owner);
    if (bytes.length != row.bytes ||
        bytes.length > maxCloudBytes ||
        sha256.convert(bytes).toString() != row.checksum) {
      throw const CloudFailure(
        'لم يكتمل تنزيل النسخة أو فشل فحص سلامتها. لم تتغير بياناتك.',
      );
    }
    final folder = await Directory(p.join(backup.root.path, 'cloud-cache'))
        .create(recursive: true);
    final file = File(p.join(folder.path, '${ids.v4()}.tamareeni'));
    try {
      await file.writeAsBytes(bytes, flush: true);
      return await backup.inspect(file);
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_auth?.cancel());
    super.dispose();
  }
}

class CloudFailure implements Exception {
  final String message;
  const CloudFailure(this.message);
  @override
  String toString() => message;
}

String cloudError(Object error) {
  if (error is CloudFailure || error is FormatException) {
    return '$error'.replaceFirst('FormatException: ', '');
  }
  if (error is AuthException) {
    if (error.code == 'over_email_send_rate_limit' ||
        error.statusCode == '429') {
      return 'انتظر قليلًا قبل طلب رمز جديد.';
    }
    if (error.code == 'otp_expired') {
      return 'الرمز غير صحيح أو منتهٍ. اطلب رمزًا جديدًا.';
    }
    if (error.code == 'email_address_not_authorized') {
      return 'إرسال البريد في الخطة الحالية متاح لبريد مالك المشروع وفريقه. يلزم إعداد SMTP لإتاحة الدخول لأي بريد آخر.';
    }
    return 'تعذر التحقق من الحساب. راجع الرمز أو اطلب رمزًا جديدًا.';
  }
  if (error is PostgrestException &&
      (error.code == '42501' || error.code == 'PGRST301')) {
    return 'انتهت صلاحية الدخول أو لا تملك الوصول. سجّل الدخول مجددًا.';
  }
  return 'تعذر إكمال الاتصال بالسحابة. تحقق من الإنترنت وأعد المحاولة؛ بياناتك المحلية محفوظة.';
}
