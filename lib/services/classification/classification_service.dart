import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqlite3/sqlite3.dart';

import '../ledger/ledger.dart';

class ClassificationService {
  static const _storage = FlutterSecureStorage();
  static const _enabledKey = 'fintrack.ai.enabled.v1';
  static const _apiKey = 'fintrack.ai.gemini.key.v1';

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
    await _storage.write(key: _enabledKey, value: enabled ? 'true' : 'false');
    if (key != null && key.trim().isNotEmpty)
      await _storage.write(key: _apiKey, value: key.trim());
    if (!enabled) await _storage.delete(key: _apiKey);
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
    final key = await apiKey;
    if (key == null || key.isEmpty) return fallback;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/gemini-3.5-flash-lite:generateContent',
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
      return Ledger.categories.containsKey(category)
          ? category as String
          : fallback;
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
