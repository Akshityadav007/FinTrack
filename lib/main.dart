import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';

import 'app/fintrack_app.dart';
import 'core/database/app_database.dart';
import 'services/backup/auto_backup_scheduler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (defaultTargetPlatform == TargetPlatform.android) {
    open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
  }
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  await AutoBackupScheduler.initialize();
  final database = await AppDatabase.open();
  runApp(FinTrackApp(database: database));
}
