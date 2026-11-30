import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

class GoogleDriveBackup {
  static const _scope = 'https://www.googleapis.com/auth/drive.file';
  static const _serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '834213749773-ksv6uahs79toi9fiq3fu3le5c9u8if8i.apps.googleusercontent.com',
  );
  final GoogleSignIn _google = GoogleSignIn(
    scopes: const [_scope],
    serverClientId: _serverClientId,
  );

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
