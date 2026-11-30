import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:sqlite3/sqlite3.dart';

import '../classification/classification_service.dart';
import '../ledger/ledger.dart';

class CsvImportResult {
  const CsvImportResult({
    required this.imported,
    required this.duplicates,
    required this.skipped,
  });
  final int imported;
  final int duplicates;
  final int skipped;
}

class CsvImportService {
  Future<CsvImportResult?> importFile(
    Database db, {
    String accountId = 'bank',
  }) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final bytes = result.files.single.bytes;
    if (bytes == null)
      throw StateError('Could not read the selected CSV file.');
    final rows = const CsvToListConverter(
      shouldParseNumbers: false,
    ).convert(utf8.decode(bytes, allowMalformed: true));
    if (rows.length < 2)
      throw const FormatException(
        'The CSV needs a header and at least one data row.',
      );
    final header = rows.first.map((value) => _key(value.toString())).toList();
    final amountColumn = _find(header, const [
      'amount',
      'transactionamount',
      'value',
    ]);
    final dateColumn = _find(header, const [
      'date',
      'transactiondate',
      'datetime',
    ]);
    final descriptionColumn = _find(header, const [
      'description',
      'merchant',
      'payee',
      'narration',
      'details',
    ]);
    final typeColumn = _find(header, const [
      'type',
      'transactiontype',
      'direction',
    ]);
    final categoryColumn = _find(header, const ['category']);
    if (amountColumn == null || descriptionColumn == null) {
      throw const FormatException(
        'CSV columns must include Amount and Description (Date, Type and Category are optional).',
      );
    }
    var imported = 0;
    var duplicates = 0;
    var skipped = 0;
    for (final row in rows.skip(1)) {
      if (row.isEmpty) continue;
      String value(int? index) => index == null || index >= row.length
          ? ''
          : row[index].toString().trim();
      final amountText = value(
        amountColumn,
      ).replaceAll(RegExp(r'[^0-9,.-]'), '').replaceAll(',', '');
      final minor = _minor(amountText);
      final description = value(descriptionColumn);
      if (minor == null || description.isEmpty) {
        skipped++;
        continue;
      }
      final typeText = value(typeColumn).toLowerCase();
      final kind =
          typeText.contains('income') ||
              typeText.contains('credit') ||
              typeText.contains('deposit')
          ? 'income'
          : 'expense';
      final date = _date(value(dateColumn)) ?? DateTime.now();
      final category =
          ClassificationService().learnedCategory(
            db: db,
            merchant: description,
            direction: kind,
          ) ??
          _category(value(categoryColumn), description, kind);
      final fingerprint = sha256
          .convert(
            utf8.encode(
              '${date.toIso8601String().substring(0, 10)}|${minor.abs()}|${kind}|${_key(description)}',
            ),
          )
          .toString();
      try {
        Ledger().post(
          db: db,
          amountMinor: minor.abs(),
          kind: kind,
          category: category,
          paymentAccount: accountId,
          occurredAt: date,
          merchant: description,
          source: 'csv',
          externalId: 'csv:$fingerprint',
        );
        imported++;
      } on SqliteException catch (error) {
        if (error.message.toLowerCase().contains('unique')) {
          duplicates++;
        } else {
          skipped++;
        }
      } on ArgumentError {
        skipped++;
      }
    }
    return CsvImportResult(
      imported: imported,
      duplicates: duplicates,
      skipped: skipped,
    );
  }

  int? _find(List<String> headers, List<String> choices) {
    for (var i = 0; i < headers.length; i++) {
      if (choices.contains(headers[i])) return i;
    }
    return null;
  }

  String _key(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  int? _minor(String value) {
    final match = RegExp(r'^-?\d+(?:\.\d{1,2})?$').firstMatch(value);
    if (match == null) return null;
    final negative = value.startsWith('-');
    final pieces = value.replaceFirst('-', '').split('.');
    final major = int.tryParse(pieces[0]);
    if (major == null) return null;
    final cents = pieces.length > 1 ? int.parse(pieces[1].padRight(2, '0')) : 0;
    final amount = major * 100 + cents;
    return negative ? -amount : amount;
  }

  DateTime? _date(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
    final parts = value.split(RegExp(r'[-/]'));
    if (parts.length != 3) return null;
    final first = int.tryParse(parts[0]);
    final second = int.tryParse(parts[1]);
    final third = int.tryParse(parts[2]);
    if (first == null || second == null || third == null) return null;
    if (first > 31) return DateTime(first, second, third);
    final year = third < 100 ? 2000 + third : third;
    return DateTime(year, second, first);
  }

  String _category(String sourceCategory, String description, String kind) {
    if (kind == 'income')
      return sourceCategory.toLowerCase().contains('salary')
          ? 'Salary'
          : 'Other income';
    final text = '$sourceCategory $description'.toLowerCase();
    if (text.contains('swiggy') ||
        text.contains('zomato') ||
        text.contains('restaurant') ||
        text.contains('food'))
      return 'Food & dining';
    if (text.contains('uber') ||
        text.contains('ola') ||
        text.contains('fuel') ||
        text.contains('metro'))
      return 'Transport';
    if (text.contains('rent') ||
        text.contains('electricity') ||
        text.contains('utility'))
      return 'Home & utilities';
    if (text.contains('pharmacy') ||
        text.contains('hospital') ||
        text.contains('health'))
      return 'Health';
    if (text.contains('amazon') || text.contains('shopping')) return 'Shopping';
    return 'Other expenses';
  }
}
