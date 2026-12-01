import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:sqlite3/sqlite3.dart';

class BackupService {
  static const _format = 'FINTRACK-BACKUP';
  static const _version = 1;
  static const _iterations = 310000;
  static const _tables = <String>[
    'ledger_accounts',
    'journal_entries',
    'journal_lines',
    'audit_events',
    'budgets',
    'goals',
    'manual_assets',
    'liabilities',
    'investment_holdings',
    'investment_trades',
    'recurring_rules',
    'transaction_candidates',
    'merchant_category_rules',
    'backup_metadata',
  ];
  static const _deleteOrder = <String>[
    'investment_trades',
    'journal_lines',
    'audit_events',
    'transaction_candidates',
    'merchant_category_rules',
    'recurring_rules',
    'budgets',
    'goals',
    'manual_assets',
    'liabilities',
    'investment_holdings',
    'journal_entries',
    'backup_metadata',
    'ledger_accounts',
  ];

  final _cipher = AesGcm.with256bits();
  final _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: 256,
  );

  Future<String?> exportToDrive(Database db, String passphrase) async {
    final data = await createEncryptedBackup(db, passphrase);
    return FilePicker.saveFile(
      dialogTitle: 'Save encrypted FinTrack backup to Google Drive',
      fileName:
          'FinTrack-${DateTime.now().toUtc().toIso8601String().substring(0, 10)}.ftbackup',
      type: FileType.custom,
      allowedExtensions: const ['ftbackup'],
      bytes: data,
    );
  }

  Future<Uint8List> createEncryptedBackup(
    Database db,
    String passphrase,
  ) async {
    _checkPassphrase(passphrase);
    final plaintext = utf8.encode(jsonEncode(_snapshot(db)));
    final salt = _cipher.newNonce();
    final nonce = _cipher.newNonce();
    final secretKey = await _kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    final box = await _cipher.encrypt(
      plaintext,
      secretKey: secretKey,
      nonce: nonce,
    );
    final envelope = <String, Object?>{
      'format': _format,
      'version': _version,
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  /// Creates the versioned Drive snapshot payload. GoogleDriveBackup wraps
  /// these bytes with the account-managed AES-GCM key before upload.
  Future<Uint8List> createDriveSnapshot(Database db) async {
    final envelope = <String, Object?>{
      'format': _format,
      'version': _version,
      'encryption': 'account-managed-key',
      'snapshot': _snapshot(db),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  /// Local scheduled generations use a random key kept in Android secure
  /// storage, so the app-private copy remains encrypted without a passphrase.
  Future<Uint8List> createDeviceEncryptedBackup(
    Database db,
    String base64Key,
  ) async {
    final key = base64Decode(base64Key);
    if (key.length != 32) {
      throw const FormatException('The local backup key is invalid.');
    }
    final nonce = _cipher.newNonce();
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(_snapshot(db))),
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': 'FINTRACK-LOCAL-BACKUP',
          'version': _version,
          'nonce': base64Encode(box.nonce),
          'ciphertext': base64Encode(box.cipherText),
          'mac': base64Encode(box.mac.bytes),
        }),
      ),
    );
  }

  Map<String, Object?> _snapshot(Database db) => {
    'schemaVersion': _version,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    'tables': {
      for (final table in _tables)
        table: db
            .select('SELECT * FROM $table')
            .map((row) => Map<String, Object?>.from(row))
            .toList(),
    },
  };

  Future<void> restoreFromDrive(Database db, String passphrase) async {
    _checkPassphrase(passphrase);
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['ftbackup'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final data = picked.files.single.bytes;
    if (data == null)
      throw StateError('The selected backup could not be read.');
    await restoreFromBytes(db, passphrase, data);
  }

  Future<void> restoreFromBytes(
    Database db,
    String? passphrase,
    Uint8List data,
  ) async {
    final envelope = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    if (envelope['format'] != _format || envelope['version'] != _version) {
      throw const FormatException('This is not a supported FinTrack backup.');
    }
    late final Map<String, dynamic> payload;
    if ((envelope['encryption'] == 'account-managed-key' ||
            envelope['encryption'] == 'google-drive-access') &&
        envelope['snapshot'] is Map<String, dynamic>) {
      payload = envelope['snapshot'] as Map<String, dynamic>;
    } else if (envelope['ciphertext'] is String) {
      if (passphrase == null) {
        throw const FormatException(
          'This older backup is passphrase-protected. Enter its recovery passphrase to restore it.',
        );
      }
      _checkPassphrase(passphrase);
      final iterations = envelope['iterations'] as int?;
      if (iterations == null || iterations < 200000 || iterations > 1000000) {
        throw const FormatException('The backup key settings are invalid.');
      }
      final kdf = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      );
      final secretKey = await kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(passphrase)),
        nonce: base64Decode(envelope['salt'] as String),
      );
      final plaintext = await _cipher.decrypt(
        SecretBox(
          base64Decode(envelope['ciphertext'] as String),
          nonce: base64Decode(envelope['nonce'] as String),
          mac: Mac(base64Decode(envelope['mac'] as String)),
        ),
        secretKey: secretKey,
      );
      payload = jsonDecode(utf8.decode(plaintext)) as Map<String, dynamic>;
    } else {
      throw const FormatException('This is not a supported FinTrack backup.');
    }

    if (payload['schemaVersion'] != _version ||
        payload['tables'] is! Map<String, dynamic>) {
      throw const FormatException('The backup contents are invalid.');
    }
    final tables = payload['tables'] as Map<String, dynamic>;
    for (final table in _tables) {
      if (tables[table] is! List && table != 'merchant_category_rules')
        throw FormatException('Backup is missing $table.');
    }

    db.execute('PRAGMA foreign_keys = OFF');
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final table in _deleteOrder) {
        db.execute('DELETE FROM $table');
      }
      for (final table in _tables) {
        final records = (tables[table] as List?) ?? const [];
        for (final raw in records) {
          final row = Map<String, Object?>.from(raw as Map);
          if (row.isEmpty) continue;
          final columns = row.keys.toList();
          final placeholders = List.filled(columns.length, '?').join(',');
          final statement = db.prepare(
            'INSERT INTO $table (${columns.join(',')}) VALUES ($placeholders)',
          );
          statement.execute(columns.map((column) => row[column]).toList());
          statement.dispose();
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      db.execute('PRAGMA foreign_keys = ON');
    }
  }

  void _checkPassphrase(String passphrase) {
    if (passphrase.trim().length < 12) {
      throw ArgumentError(
        'Use a recovery passphrase with at least 12 characters.',
      );
    }
  }

  bool requiresPassphrase(Uint8List data) {
    try {
      final envelope = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      return envelope['ciphertext'] is String;
    } catch (_) {
      return true;
    }
  }
}
