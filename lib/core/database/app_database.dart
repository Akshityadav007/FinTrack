import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../services/ledger/ledger.dart';

class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;
  static const _secureStorage = FlutterSecureStorage();
  static const _keyName = 'fintrack.database.key.v1';

  static Future<AppDatabase> open() async {
    final support = await getApplicationSupportDirectory();
    final key = await _loadOrCreateKey();
    final db = sqlite3.open('${support.path}/fintrack.db');
    // The SQLCipher native library is installed before opening the database in main().
    db.execute('PRAGMA key = "x\'$key\'";');
    if (db.select('PRAGMA cipher_version;').isEmpty) {
      db.dispose();
      throw StateError(
        'SQLCipher is unavailable. Check the native SQLCipher dependency.',
      );
    }
    db.execute('PRAGMA foreign_keys = ON;');
    db.execute('PRAGMA journal_mode = WAL;');
    final schema = <String>[
      '''CREATE TABLE IF NOT EXISTS ledger_accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('asset','liability','income','expense','equity')),
        subtype TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'INR',
        is_financial_account INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS journal_entries (
        id TEXT PRIMARY KEY,
        entry_type TEXT NOT NULL DEFAULT 'expense',
        occurred_at TEXT NOT NULL,
        description TEXT NOT NULL,
        category TEXT NOT NULL,
        merchant TEXT,
        note TEXT,
        source TEXT NOT NULL,
        external_id TEXT UNIQUE,
        reversed_by TEXT,
        created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS journal_lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id TEXT NOT NULL REFERENCES journal_entries(id),
        account_id TEXT NOT NULL REFERENCES ledger_accounts(id),
        debit_minor INTEGER NOT NULL DEFAULT 0 CHECK(debit_minor >= 0),
        credit_minor INTEGER NOT NULL DEFAULT 0 CHECK(credit_minor >= 0),
        CHECK((debit_minor > 0 AND credit_minor = 0) OR (credit_minor > 0 AND debit_minor = 0))
      )''',
      'CREATE INDEX IF NOT EXISTS journal_entries_date ON journal_entries(occurred_at DESC)',
      'CREATE INDEX IF NOT EXISTS journal_lines_entry ON journal_lines(entry_id)',
      '''CREATE TABLE IF NOT EXISTS audit_events (
        id TEXT PRIMARY KEY,
        entry_id TEXT NOT NULL,
        action TEXT NOT NULL,
        happened_at TEXT NOT NULL,
        details TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS budgets (
        id TEXT PRIMARY KEY,
        category TEXT NOT NULL,
        period_month TEXT NOT NULL,
        limit_minor INTEGER NOT NULL CHECK(limit_minor > 0),
        created_at TEXT NOT NULL,
        UNIQUE(category, period_month)
      )''',
      '''CREATE TABLE IF NOT EXISTS goals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        target_minor INTEGER NOT NULL CHECK(target_minor > 0),
        current_minor INTEGER NOT NULL DEFAULT 0 CHECK(current_minor >= 0),
        target_date TEXT,
        kind TEXT NOT NULL DEFAULT 'savings',
        created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS manual_assets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        value_minor INTEGER NOT NULL CHECK(value_minor >= 0),
        valued_at TEXT NOT NULL,
        created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS liabilities (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        original_minor INTEGER NOT NULL CHECK(original_minor >= 0),
        outstanding_minor INTEGER NOT NULL CHECK(outstanding_minor >= 0),
        interest_bps INTEGER,
        due_date TEXT,
        updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS investment_holdings (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        symbol TEXT,
        kind TEXT NOT NULL,
        quantity_micros INTEGER NOT NULL DEFAULT 0 CHECK(quantity_micros >= 0),
        invested_minor INTEGER NOT NULL DEFAULT 0 CHECK(invested_minor >= 0),
        current_value_minor INTEGER NOT NULL DEFAULT 0 CHECK(current_value_minor >= 0),
        updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS investment_trades (
        id TEXT PRIMARY KEY,
        holding_id TEXT NOT NULL REFERENCES investment_holdings(id),
        side TEXT NOT NULL CHECK(side IN ('buy','sell','dividend','valuation')),
        quantity_micros INTEGER NOT NULL DEFAULT 0,
        amount_minor INTEGER NOT NULL CHECK(amount_minor >= 0),
        occurred_at TEXT NOT NULL,
        journal_entry_id TEXT REFERENCES journal_entries(id)
      )''',
      '''CREATE TABLE IF NOT EXISTS recurring_rules (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        entry_type TEXT NOT NULL CHECK(entry_type IN ('income','expense')),
        category TEXT NOT NULL,
        account_id TEXT NOT NULL REFERENCES ledger_accounts(id),
        frequency TEXT NOT NULL CHECK(frequency IN ('monthly','weekly','yearly')),
        next_due TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS transaction_candidates (
        id TEXT PRIMARY KEY,
        source TEXT NOT NULL,
        external_id TEXT UNIQUE,
        amount_minor INTEGER,
        direction TEXT,
        merchant TEXT,
        category TEXT,
        occurred_at TEXT,
        account_hint TEXT,
        description TEXT NOT NULL,
        confidence REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','dismissed')),
        created_at TEXT NOT NULL
      )''',
      '''CREATE INDEX IF NOT EXISTS candidate_status_date ON transaction_candidates(status, occurred_at DESC)''',
      '''CREATE TABLE IF NOT EXISTS merchant_category_rules (
        merchant_key TEXT NOT NULL,
        merchant_label TEXT NOT NULL,
        direction TEXT NOT NULL CHECK(direction IN ('income','expense')),
        category TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY(merchant_key,direction)
      )''',
      '''CREATE TABLE IF NOT EXISTS backup_metadata (
        id TEXT PRIMARY KEY,
        created_at TEXT NOT NULL,
        schema_version INTEGER NOT NULL,
        checksum TEXT NOT NULL,
        destination TEXT NOT NULL
      )''',
    ];
    for (final statement in schema) {
      db.execute(statement);
    }
    final instance = AppDatabase._(db);
    instance._seedAccounts();
    return instance;
  }

  static Future<String> _loadOrCreateKey() async {
    var key = await _secureStorage.read(key: _keyName);
    if (key != null) return key;
    final random = Random.secure();
    key = List<String>.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _secureStorage.write(key: _keyName, value: key);
    return key;
  }

  void _seedAccounts() {
    final now = DateTime.now().toUtc().toIso8601String();
    final defaults = <(String, String, String, String, bool)>[
      ('cash', 'Cash', 'asset', 'cash', true),
      ('bank', 'Bank account', 'asset', 'bank', true),
      ('wallet', 'Digital wallet', 'asset', 'wallet', true),
      ('card', 'Credit card', 'liability', 'credit_card', true),
      ('food', 'Food & dining', 'expense', 'category', false),
      ('home', 'Home & utilities', 'expense', 'category', false),
      ('transport', 'Transport', 'expense', 'category', false),
      ('shopping', 'Shopping', 'expense', 'category', false),
      ('health', 'Health', 'expense', 'category', false),
      ('other_expense', 'Other expenses', 'expense', 'category', false),
      ('salary', 'Salary', 'income', 'category', false),
      ('other_income', 'Other income', 'income', 'category', false),
      ('investments', 'Investments', 'asset', 'investment', true),
      ('opening_equity', 'Opening balance', 'equity', 'opening', false),
    ];
    final insert = _db.prepare(
      '''INSERT OR IGNORE INTO ledger_accounts
      (id,name,kind,subtype,currency,is_financial_account,created_at) VALUES (?,?,?,?,?,?,?)''',
    );
    for (final row in defaults) {
      insert.execute([
        row.$1,
        row.$2,
        row.$3,
        row.$4,
        'INR',
        row.$5 ? 1 : 0,
        now,
      ]);
    }
    insert.dispose();
  }

  final Ledger ledger = Ledger();
  Database get raw => _db;
  void close() => _db.dispose();
}
