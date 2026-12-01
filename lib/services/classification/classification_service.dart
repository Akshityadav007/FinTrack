import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqlite3/sqlite3.dart';

import '../ledger/ledger.dart';

class ClassificationService {
  static const _storage = FlutterSecureStorage();
  static const _enabledKey = 'fintrack.ai.enabled.v1';
  static const _apiKey = 'fintrack.ai.gemini.key.v1';
  static const _model = 'gemini-3.5-flash-lite';

  Future<bool> get enabled async =>
      await _storage.read(key: _enabledKey) == 'true';
  Future<String?> get apiKey => _storage.read(key: _apiKey);

  String? learnedCategory({
    required Database db,
    required String merchant,
    required String direction,
  }) {
    final key = _merchantKey(merchant);
    if (key.isEmpty) return null;
    final rows = db.select(
      'SELECT merchant_key,category FROM merchant_category_rules WHERE direction=? ORDER BY length(merchant_key) DESC',
      [direction],
    );
    for (final row in rows) {
      final learnedKey = row['merchant_key'] as String;
      if (key == learnedKey || key.startsWith('$learnedKey ')) {
        final category = row['category'] as String;
        if (Ledger.categories.containsKey(category)) return category;
      }
    }
    return null;
  }

  void rememberCategory({
    required Database db,
    required String merchant,
    required String direction,
    required String category,
  }) {
    final key = _merchantKey(merchant);
    if (key.isEmpty ||
        (direction != 'income' && direction != 'expense') ||
        !Ledger.categories.containsKey(category)) {
      return;
    }
    db.execute(
      '''INSERT INTO merchant_category_rules(merchant_key,merchant_label,direction,category,updated_at)
      VALUES(?,?,?,?,?) ON CONFLICT(merchant_key,direction) DO UPDATE SET
      merchant_label=excluded.merchant_label,category=excluded.category,updated_at=excluded.updated_at''',
      [
        key,
        merchant.trim(),
        direction,
        category,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  String _merchantKey(String merchant) => merchant
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');

  Future<void> configure({required bool enabled, String? key}) async {
    if (enabled) {
      if (key != null && key.trim().isNotEmpty) {
        await _storage.write(key: _apiKey, value: key.trim());
      }
      await _storage.write(key: _enabledKey, value: 'true');
      return;
    }
    await _storage.delete(key: _apiKey);
    await _storage.write(key: _enabledKey, value: 'false');
  }

  Future<void> validateApiKey(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) {
      throw const GeminiApiKeyException('Enter a Gemini API key first.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .postUrl(
            Uri.https(
              'generativelanguage.googleapis.com',
              '/v1beta/models/$_model:generateContent',
            ),
          )
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set('x-goog-api-key', key);
      request.write(
        jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': 'Reply with the single word OK.'},
              ],
            },
          ],
          'generationConfig': {'temperature': 0, 'maxOutputTokens': 8},
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 300) return;

      final providerMessage = _providerErrorMessage(body);
      final detail = providerMessage == null || providerMessage.isEmpty
          ? ''
          : ' Google says: $providerMessage';
      switch (response.statusCode) {
        case 400:
        case 401:
          throw GeminiApiKeyException(
            'Google rejected this Gemini API key. Check that it was copied completely and belongs to a Google AI Studio project.$detail',
          );
        case 403:
          throw GeminiApiKeyException(
            'Google accepted the request but denied access. Check the key restrictions and that the Gemini API is available for its project.$detail',
          );
        case 404:
          throw GeminiApiKeyException(
            'The key reached Google, but the selected Gemini model is unavailable to this project.$detail',
          );
        case 429:
          throw GeminiApiKeyException(
            'The key reached Google, but its quota or rate limit is currently exhausted. Check AI Studio usage and try again later.$detail',
          );
        default:
          throw GeminiApiKeyException(
            'Google Gemini could not verify this key right now (HTTP ${response.statusCode}). Try again later.$detail',
          );
      }
    } on GeminiApiKeyException {
      rethrow;
    } on SocketException {
      throw const GeminiApiKeyException(
        'Could not reach Google Gemini. Check your internet connection and try again.',
      );
    } on HttpException {
      throw const GeminiApiKeyException(
        'The connection to Google Gemini failed. Check your internet connection and try again.',
      );
    } on TimeoutException {
      throw const GeminiApiKeyException(
        'Google Gemini took too long to respond. Check your connection and try again.',
      );
    } on FormatException {
      throw const GeminiApiKeyException(
        'Google returned an unreadable response. Try again in a moment.',
      );
    } on Exception {
      throw const GeminiApiKeyException(
        'Could not verify the Gemini API key. Check your connection and try again.',
      );
    } finally {
      client.close(force: true);
    }
  }

  String? _providerErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      return (decoded['error'] as Map<String, dynamic>?)?['message'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<String> classify({
    required Database db,
    required String merchant,
    required String direction,
  }) async {
    final learned = learnedCategory(
      db: db,
      merchant: merchant,
      direction: direction,
    );
    if (learned != null) return learned;
    final fallback = local(merchant, direction);
    if (!await enabled) return fallback;

    // Keep the free, deterministic rules on-device. Ask Gemini only when
    // those rules have no useful match; repeat merchants are handled by the
    // saved rule above after their first successful Gemini classification.
    if (fallback != 'Other expenses' && fallback != 'Other income') {
      return fallback;
    }

    final key = await apiKey;
    if (key == null || key.isEmpty) return fallback;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/$_model:generateContent',
      );
      final request = await client.postUrl(uri);
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set('x-goog-api-key', key);
      // The prompt contains only a merchant label. No notification body, amount, account, or user identifier is sent.
      request.write(
        jsonEncode({
          'contents': [
            {
              'parts': [
                {
                  'text':
                      'Classify this merchant as one category only: ${Ledger.categories.keys.join(', ')}. Return JSON only: {"category":"..."}. Merchant: ${merchant.substring(0, merchant.length.clamp(0, 80))}',
                },
              ],
            },
          ],
          'generationConfig': {
            'temperature': 0,
            'responseMimeType': 'application/json',
            'maxOutputTokens': 16,
          },
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300)
        return fallback;
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final text =
          decoded['candidates']?[0]?['content']?['parts']?[0]?['text']
              as String?;
      if (text == null) return fallback;
      final category = (jsonDecode(text) as Map<String, dynamic>)['category'];
      if (!Ledger.categories.containsKey(category)) return fallback;

      // Cache successful results in the existing merchant rules table. A
      // user's later correction can replace this category through the same
      // learning path, and future occurrences won't use API tokens.
      rememberCategory(
        db: db,
        merchant: merchant,
        direction: direction,
        category: category as String,
      );
      return category;
    } catch (_) {
      return fallback;
    } finally {
      client.close(force: true);
    }
  }

  String local(String merchant, String direction) {
    if (direction == 'income')
      return merchant.toLowerCase().contains('salary')
          ? 'Salary'
          : 'Other income';
    final text = merchant.toLowerCase();
    if (['swiggy', 'zomato', 'restaurant', 'food', 'cafe'].any(text.contains))
      return 'Food & dining';
    if (['uber', 'ola', 'fuel', 'metro', 'taxi'].any(text.contains))
      return 'Transport';
    if (['rent', 'electricity', 'utility', 'broadband'].any(text.contains))
      return 'Home & utilities';
    if (['pharmacy', 'hospital', 'health'].any(text.contains)) return 'Health';
    if (['amazon', 'flipkart', 'shopping'].any(text.contains))
      return 'Shopping';
    return 'Other expenses';
  }
}

class GeminiApiKeyException implements Exception {
  const GeminiApiKeyException(this.message);
  final String message;

  @override
  String toString() => message;
}
