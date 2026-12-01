import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/database/app_database.dart';
import 'backup_service.dart';
import 'google_drive_backup.dart';

const _autoPassphraseKey = 'fintrack.backup.auto.passphrase.v1';
const _autoLocalKey = 'fintrack.backup.auto.local-key.v1';
const _autoEnabledKey = 'fintrack.backup.auto.enabled.v1';
const _storage = FlutterSecureStorage();
const _taskName = 'fintrack.daily.encrypted.backup';

class AutoBackupScheduler {
  static Future<void> initialize() =>
      Workmanager().initialize(finTrackBackupDispatcher);

  static Future<bool> get isEnabled async =>
      await _storage.read(key: _autoEnabledKey) == 'true';
  static Future<String?> get previousRecoveryPassphrase =>
      _storage.read(key: _autoPassphraseKey);

  static Future<void> enable() async {
    await _ensureLocalKey();
    await _storage.write(key: _autoEnabledKey, value: 'true');
    await Workmanager().registerPeriodicTask(
      'fintrack-daily-backup',
      _taskName,
      frequency: const Duration(hours: 24),
      initialDelay: const Duration(hours: 24),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  static Future<void> disable() async {
    await Workmanager().cancelByUniqueName('fintrack-daily-backup');
    await _storage.write(key: _autoEnabledKey, value: 'false');
  }
}

Future<String> _ensureLocalKey() async {
  final existing = await _storage.read(key: _autoLocalKey);
  if (existing != null) {
    try {
      if (base64Decode(existing).length == 32) return existing;
    } catch (_) {}
  }
  final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  final key = base64Encode(bytes);
  await _storage.write(key: _autoLocalKey, value: key);
  return key;
}

@pragma('vm:entry-point')
void finTrackBackupDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != _taskName) return true;
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    if (defaultTargetPlatform == TargetPlatform.android) {
      open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
    }
    final enabled = await _storage.read(key: _autoEnabledKey) == 'true';
    if (!enabled) return false;
    AppDatabase? database;
    try {
      final localKey = await _ensureLocalKey();
      database = await AppDatabase.open();
      final backup = BackupService();
      final localBytes = await backup.createDeviceEncryptedBackup(
        database.raw,
        localKey,
      );
      final driveSnapshot = await backup.createDriveSnapshot(database.raw);
      final drive = GoogleDriveBackup();
      final driveBytes = await drive.encryptBackup(
        driveSnapshot,
        interactive: false,
      );
      final support = await getApplicationSupportDirectory();
      final folder = Directory('${support.path}/encrypted-backups');
      await folder.create(recursive: true);
      final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      await File(
        '${folder.path}/FinTrack-$day.ftbackup',
      ).writeAsBytes(localBytes, flush: true);
      await _pruneLocal(folder);
      try {
        await drive.upload(driveBytes, interactive: false);
      } catch (_) {
        // A local encrypted generation is still useful when Google needs renewed consent.
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      database?.close();
    }
  });
}

Future<void> _pruneLocal(Directory directory) async {
  final files = await directory
      .list()
      .where((entry) => entry is File && entry.path.endsWith('.ftbackup'))
      .cast<File>()
      .toList();
  files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  for (final old in files.skip(30)) {
    try {
      await old.delete();
    } catch (_) {}
  }
}
