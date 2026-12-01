import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

class GoogleDriveBackup {
  static const _scope = 'https://www.googleapis.com/auth/drive.file';
  static const _appDataScope = 'https://www.googleapis.com/auth/drive.appdata';
  static const _keyFilePrefix = 'fintrack-backup-key-v1-';
  static const _encryptedBackupFormat = 'FINTRACK-ACCOUNT-ENCRYPTED-BACKUP';
  static const _serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '834213749773-ksv6uahs79toi9fiq3fu3le5c9u8if8i.apps.googleusercontent.com',
  );
  final GoogleSignIn _google = GoogleSignIn(
    scopes: const [_scope, _appDataScope],
    serverClientId: _serverClientId,
  );
  final _cipher = AesGcm.with256bits();

  /// Encrypt with a random key stored in this app's hidden Drive data folder.
  /// Signing in to the same Google account lets FinTrack retrieve the key on a
  /// replacement device without asking the user to remember a passphrase.
  Future<Uint8List> encryptBackup(
    Uint8List plaintext, {
    bool interactive = true,
  }) async {
    final material = await _accountKey(interactive: interactive);
    final nonce = _cipher.newNonce();
    final box = await _cipher.encrypt(
      plaintext,
      secretKey: SecretKey(base64Decode(material.key)),
      nonce: nonce,
    );
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': _encryptedBackupFormat,
          'version': 1,
          'keyId': material.id,
          'nonce': base64Encode(box.nonce),
          'ciphertext': base64Encode(box.cipherText),
          'mac': base64Encode(box.mac.bytes),
        }),
      ),
    );
  }

  Future<String> uploadAccountEncryptedBackup(
    Uint8List snapshot, {
    bool interactive = true,
  }) async {
    final encrypted = await encryptBackup(snapshot, interactive: interactive);
    return upload(encrypted, interactive: interactive);
  }

  /// Decrypt a current account-key backup. Legacy backups are returned intact
  /// for BackupService to restore with their existing recovery passphrase.
  Future<Uint8List> decryptBackup(Uint8List bytes) async {
    final envelope = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (envelope['format'] != _encryptedBackupFormat) return bytes;
    final keyId = envelope['keyId'] as String?;
    if (keyId == null || keyId.isEmpty) {
      throw const FormatException(
        'The backup account key reference is missing.',
      );
    }
    final material = await _accountKey(keyId: keyId);
    final plaintext = await _cipher.decrypt(
      SecretBox(
        base64Decode(envelope['ciphertext'] as String),
        nonce: base64Decode(envelope['nonce'] as String),
        mac: Mac(base64Decode(envelope['mac'] as String)),
      ),
      secretKey: SecretKey(base64Decode(material.key)),
    );
    return Uint8List.fromList(plaintext);
  }

  Future<({String id, String key})> _accountKey({
    String? keyId,
    bool interactive = true,
  }) async {
    final token = await _accessToken(interactive: interactive);
    final files = await _listAccountKeyFiles(token);
    Map<String, dynamic>? selected;
    if (keyId != null) {
      final name = '$_keyFilePrefix$keyId.json';
      for (final file in files) {
        if (file['name'] == name) selected = file;
      }
      if (selected == null) {
        throw StateError(
          'The encryption key for this backup was not found in this Google account.',
        );
      }
    } else if (files.isNotEmpty) {
      files.sort((a, b) {
        final aDate = DateTime.tryParse(a['createdTime']?.toString() ?? '');
        final bDate = DateTime.tryParse(b['createdTime']?.toString() ?? '');
        if (aDate == null || bDate == null) return 0;
        return aDate.compareTo(bDate);
      });
      selected = files.first;
    }

    if (selected != null) {
      final fileId = selected['id'] as String;
      final response = await http
          .get(
            Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
              'alt': 'media',
            }),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw StateError(
          'Could not read the encryption key from Google Drive.',
        );
      }
      final stored = jsonDecode(response.body) as Map<String, dynamic>;
      final id = stored['id'] as String?;
      final key = stored['key'] as String?;
      if (id == null || key == null || base64Decode(key).length != 32) {
        throw const FormatException(
          'The Google Drive encryption key is invalid.',
        );
      }
      if (keyId != null && id != keyId) {
        throw const FormatException(
          'The backup encryption key does not match.',
        );
      }
      return (id: id, key: key);
    }

    if (keyId != null) {
      throw StateError('The encryption key for this backup is unavailable.');
    }
    final random = Random.secure();
    final key = base64Encode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final id = base64UrlEncode(
      List<int>.generate(18, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
    final stored = jsonEncode({'id': id, 'key': key});
    final boundary = 'fintrack_key_${DateTime.now().microsecondsSinceEpoch}';
    final metadata = jsonEncode({
      'name': '$_keyFilePrefix$id.json',
      'mimeType': 'application/json',
      'parents': ['appDataFolder'],
    });
    final body = BytesBuilder()
      ..add(
        utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n',
        ),
      )
      ..add(
        utf8.encode('--$boundary\r\nContent-Type: application/json\r\n\r\n'),
      )
      ..add(utf8.encode(stored))
      ..add(utf8.encode('\r\n--$boundary--'));
    final response = await http
        .post(
          Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
            'uploadType': 'multipart',
            'fields': 'id,name',
          }),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'multipart/related; boundary=$boundary',
          },
          body: body.takeBytes(),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw StateError(
        'Could not save the encryption key to Google Drive '
        '(${response.statusCode}): ${_error(response.body)}',
      );
    }
    return (id: id, key: key);
  }

  Future<List<Map<String, dynamic>>> _listAccountKeyFiles(String token) async {
    final response = await http
        .get(
          Uri.https('www.googleapis.com', '/drive/v3/files', {
            'spaces': 'appDataFolder',
            'q':
                "'appDataFolder' in parents and name contains '$_keyFilePrefix' and trashed = false",
            'orderBy': 'createdTime',
            'pageSize': '100',
            'fields': 'files(id,name,createdTime)',
          }),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw StateError(
        'Could not access FinTrack encryption settings in Google Drive '
        '(${response.statusCode}): ${_error(response.body)}',
      );
    }
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    return ((result['files'] as List?) ?? [])
        .whereType<Map>()
        .map((file) => Map<String, dynamic>.from(file))
        .toList();
  }

  Future<GoogleSignInAccount?> connect({bool interactive = true}) async {
    var account = _google.currentUser;
    account ??= await _google.signInSilently();
    if (account == null && interactive) account = await _google.signIn();
    return account;
  }

  Future<List<Map<String, String>>> listBackups({
    bool interactive = true,
  }) async {
    final token = await _accessToken(interactive: interactive);
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'q': "mimeType = 'application/vnd.fintrack.backup' and trashed = false",
      'orderBy': 'createdTime desc',
      'pageSize': '50',
      'fields': 'files(id,name,createdTime,size)',
    });
    final response = await http
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200)
      throw StateError('Google Drive list failed (${response.statusCode}).');
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    return ((result['files'] as List?) ?? [])
        .whereType<Map>()
        .map(
          (file) => {
            'id': file['id'].toString(),
            'name': file['name'].toString(),
            'createdTime': (file['createdTime'] ?? '').toString(),
            'size': (file['size'] ?? '').toString(),
          },
        )
        .toList();
  }

  Future<String> upload(
    Uint8List encryptedBackup, {
    bool interactive = true,
  }) async {
    final token = await _accessToken(interactive: interactive);
    final boundary = 'fintrack_${DateTime.now().microsecondsSinceEpoch}';
    final name =
        'FinTrack-${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}.ftbackup';
    final metadata = jsonEncode({
      'name': name,
      'mimeType': 'application/vnd.fintrack.backup',
    });
    final body = BytesBuilder()
      ..add(
        utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n',
        ),
      )
      ..add(
        utf8.encode(
          '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n',
        ),
      )
      ..add(encryptedBackup)
      ..add(utf8.encode('\r\n--$boundary--'));
    final uri = Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
      'uploadType': 'multipart',
      'fields': 'id,name,createdTime,size',
    });
    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'multipart/related; boundary=$boundary',
          },
          body: body.takeBytes(),
        )
        .timeout(const Duration(seconds: 90));
    if (response.statusCode != 200 && response.statusCode != 201)
      throw StateError(
        'Google Drive upload failed (${response.statusCode}): ${_error(response.body)}',
      );
    final id =
        (jsonDecode(response.body) as Map<String, dynamic>)['id'] as String;
    final verification = await http
        .get(
          Uri.https('www.googleapis.com', '/drive/v3/files/$id', {
            'alt': 'media',
          }),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 90));
    if (verification.statusCode != 200 ||
        sha256.convert(verification.bodyBytes).toString() !=
            sha256.convert(encryptedBackup).toString()) {
      throw StateError('Google Drive backup upload could not be verified.');
    }
    await _pruneRemote(token);
    return id;
  }

  Future<Uint8List> download(String fileId) async {
    final token = await _accessToken(interactive: true);
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
      'alt': 'media',
    });
    final response = await http
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 90));
    if (response.statusCode != 200)
      throw StateError(
        'Google Drive download failed (${response.statusCode}).',
      );
    return response.bodyBytes;
  }

  Future<String> _accessToken({required bool interactive}) async {
    final account = await connect(interactive: interactive);
    if (account == null) throw StateError('Google sign-in was canceled.');
    final token = (await account.authentication).accessToken;
    if (token == null || token.isEmpty)
      throw StateError(
        'Google did not provide a Drive access token. Check the OAuth Android client configuration.',
      );
    return token;
  }

  Future<void> _pruneRemote(String token) async {
    try {
      final files = await listBackups(interactive: false);
      for (final file in files.skip(30)) {
        final response = await http
            .delete(
              Uri.https('www.googleapis.com', '/drive/v3/files/${file['id']}'),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 204) break;
      }
    } catch (_) {}
  }

  String _error(String body) {
    try {
      return ((jsonDecode(body) as Map<String, dynamic>)['error']
              as Map)['message']
          .toString();
    } catch (_) {
      return 'request rejected';
    }
  }
}
