import 'package:sqlite3/sqlite3.dart';

class Ledger {
  static const categories = <String, String>{
    'Food & dining': 'food',
    'Home & utilities': 'home',
    'Transport': 'transport',
    'Shopping': 'shopping',
    'Health': 'health',
    'Other expenses': 'other_expense',
    'Salary': 'salary',
    'Other income': 'other_income',
  };

  void post({
    required Database db,
    required int amountMinor,
    required String kind,
    required String category,
    required String paymentAccount,
    required DateTime occurredAt,
    String? merchant,
    String? note,
    String source = 'manual',
    String? externalId,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    if (kind != 'income' && kind != 'expense') {
      throw ArgumentError('Unsupported transaction type.');
    }
    final categoryAccount = categories[category];
    if (categoryAccount == null) {
      throw ArgumentError('Choose a valid category.');
    }
    final account = db.select(
      '''SELECT kind,subtype FROM ledger_accounts
      WHERE id=? AND is_financial_account=1''',
      [paymentAccount],
    );
    if (account.isEmpty) {
      throw ArgumentError('Choose a valid financial account.');
    }
    final accountKind = account.first['kind'] as String;
    final subtype = account.first['subtype'] as String;
    if (subtype == 'investment' ||
        (kind == 'income' && accountKind != 'asset')) {
      throw ArgumentError('Choose a suitable account for this entry.');
    }
    final entryId = _id();
    final transaction = db.prepare('''
      INSERT INTO journal_entries (id,entry_type,occurred_at,description,category,merchant,note,source,external_id,created_at)
      VALUES (?,?,?,?,?,?,?,?,?,?)
    ''');
    final line = db.prepare('''
      INSERT INTO journal_lines (entry_id,account_id,debit_minor,credit_minor) VALUES (?,?,?,?)
    ''');
    db.execute('BEGIN IMMEDIATE');
    try {
      transaction.execute([
        entryId,
        kind,
        occurredAt.toUtc().toIso8601String(),
        merchant?.trim().isNotEmpty == true ? merchant!.trim() : category,
        category,
        merchant?.trim(),
        note?.trim(),
        source,
        externalId,
        DateTime.now().toUtc().toIso8601String(),
      ]);
      if (kind == 'expense') {
        line.execute([entryId, categoryAccount, amountMinor, 0]);
        line.execute([entryId, paymentAccount, 0, amountMinor]);
      } else {
        line.execute([entryId, paymentAccount, amountMinor, 0]);
        line.execute([entryId, categoryAccount, 0, amountMinor]);
      }
      db.execute(
        '''INSERT INTO audit_events (id,entry_id,action,happened_at,details)
        VALUES ('${_id()}','$entryId','posted','${DateTime.now().toUtc().toIso8601String()}','{}')''',
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      transaction.dispose();
      line.dispose();
    }
  }

  void reverse({
    required Database db,
    required String entryId,
    String reason = 'User reversal',
  }) {
    final entries = db.select(
      '''SELECT id,entry_type,description,category,merchant,note,source,reversed_by
      FROM journal_entries WHERE id=?''',
      [entryId],
    );
    if (entries.isEmpty) throw ArgumentError('Entry not found.');
    if (entries.first['reversed_by'] != null)
      throw ArgumentError('This entry has already been reversed.');
    final original = entries.first;
    final lines = db.select(
      'SELECT account_id,debit_minor,credit_minor FROM journal_lines WHERE entry_id=?',
      [entryId],
    );
    if (lines.length < 2)
      throw StateError('The entry is incomplete and cannot be reversed.');
    final id = _id();
    final now = DateTime.now().toUtc().toIso8601String();
    db.execute('BEGIN IMMEDIATE');
    try {
      final entry = db.prepare('''INSERT INTO journal_entries
        (id,entry_type,occurred_at,description,category,merchant,note,source,created_at)
        VALUES (?,'reversal',?,?,?,?,?,'manual',?)''');
      entry.execute([
        id,
        now,
        'Reversal: ${original['description']}',
        original['category'],
        original['merchant'],
        reason,
        now,
      ]);
      entry.dispose();
      final insertLine = db.prepare(
        'INSERT INTO journal_lines (entry_id,account_id,debit_minor,credit_minor) VALUES (?,?,?,?)',
      );
      for (final line in lines) {
        insertLine.execute([
          id,
          line['account_id'],
          line['credit_minor'],
          line['debit_minor'],
        ]);
      }
      insertLine.dispose();
      final update = db.prepare(
        'UPDATE journal_entries SET reversed_by=? WHERE id=?',
      );
      update.execute([id, entryId]);
      update.dispose();
      final audit = db.prepare(
        'INSERT INTO audit_events (id,entry_id,action,happened_at,details) VALUES (?,?,\'reversed\',?,?)',
      );
      audit.execute([_id(), entryId, now, reason]);
      audit.dispose();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  String correct({
    required Database db,
    required String entryId,
    required int amountMinor,
    required String kind,
    required String category,
    required String paymentAccount,
    required DateTime occurredAt,
    String? merchant,
    String? note,
  }) {
    if (amountMinor <= 0)
      throw ArgumentError('Amount must be greater than zero.');
    if (!['income', 'expense'].contains(kind))
      throw ArgumentError(
        'Only income and expense entries can be edited here.',
      );
    final categoryAccount = categories[category];
    if (categoryAccount == null)
      throw ArgumentError('Choose a valid category.');
    final account = db.select(
      'SELECT kind,subtype FROM ledger_accounts WHERE id=? AND is_financial_account=1',
      [paymentAccount],
    );
    if (account.isEmpty ||
        account.first['subtype'] == 'investment' ||
        (kind == 'income' && account.first['kind'] != 'asset')) {
      throw ArgumentError('Choose a suitable financial account.');
    }
    final original = db.select(
      'SELECT id,description,category,reversed_by FROM journal_entries WHERE id=?',
      [entryId],
    );
    if (original.isEmpty || original.first['reversed_by'] != null)
      throw ArgumentError('This entry can no longer be edited.');
    final oldLines = db.select(
      'SELECT account_id,debit_minor,credit_minor FROM journal_lines WHERE entry_id=?',
      [entryId],
    );
    if (oldLines.length < 2)
      throw StateError('The entry is incomplete and cannot be edited.');
    final reversalId = _id();
    final replacementId = _id();
    final now = DateTime.now().toUtc().toIso8601String();
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        'INSERT INTO journal_entries(id,entry_type,occurred_at,description,category,note,source,created_at) VALUES(?,\'reversal\',?,?,?,?,\'manual-edit\',?)',
        [
          reversalId,
          now,
          'Correction reversal: ${original.first['description']}',
          original.first['category'],
          'Replaced by edited entry',
          now,
        ],
      );
      final line = db.prepare(
        'INSERT INTO journal_lines(entry_id,account_id,debit_minor,credit_minor) VALUES(?,?,?,?)',
      );
      for (final old in oldLines) {
        line.execute([
          reversalId,
          old['account_id'],
          old['credit_minor'],
          old['debit_minor'],
        ]);
      }
      line.dispose();
      db.execute('UPDATE journal_entries SET reversed_by=? WHERE id=?', [
        reversalId,
        entryId,
      ]);
      db.execute(
        'INSERT INTO journal_entries(id,entry_type,occurred_at,description,category,merchant,note,source,created_at) VALUES(?,?,?,?,?,?,?,\'manual-edit\',?)',
        [
          replacementId,
          kind,
          occurredAt.toUtc().toIso8601String(),
          merchant?.trim().isNotEmpty == true ? merchant!.trim() : category,
          category,
          merchant?.trim(),
          note?.trim(),
          now,
        ],
      );
      final corrected = db.prepare(
        'INSERT INTO journal_lines(entry_id,account_id,debit_minor,credit_minor) VALUES(?,?,?,?)',
      );
      if (kind == 'expense') {
        corrected.execute([replacementId, categoryAccount, amountMinor, 0]);
        corrected.execute([replacementId, paymentAccount, 0, amountMinor]);
      } else {
        corrected.execute([replacementId, paymentAccount, amountMinor, 0]);
        corrected.execute([replacementId, categoryAccount, 0, amountMinor]);
      }
      corrected.dispose();
      db.execute(
        'INSERT INTO audit_events(id,entry_id,action,happened_at,details) VALUES(?,?,\'corrected\',?,?)',
        [_id(), entryId, now, '{"replacement":"$replacementId"}'],
      );
      db.execute(
        'INSERT INTO audit_events(id,entry_id,action,happened_at,details) VALUES(?,?,\'posted\',?,\'{}\')',
        [_id(), replacementId, now],
      );
      db.execute('COMMIT');
      return replacementId;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void setOpeningBalance({
    required Database db,
    required String accountId,
    required int amountMinor,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError('Opening balance must be greater than zero.');
    }
    final accounts = db.select(
      '''SELECT name,kind FROM ledger_accounts
      WHERE id=? AND is_financial_account=1''',
      [accountId],
    );
    if (accounts.isEmpty) {
      throw ArgumentError('Choose a valid financial account.');
    }
    final account = accounts.first;
    final duplicate = db.select(
      'SELECT 1 FROM journal_entries WHERE external_id=?',
      ['opening:$accountId'],
    );
    if (duplicate.isNotEmpty) {
      throw ArgumentError(
        'An opening balance is already set for this account.',
      );
    }
    final id = _id();
    final occurred = DateTime.now().toUtc().toIso8601String();
    db.execute('BEGIN IMMEDIATE');
    try {
      final entry = db.prepare('''INSERT INTO journal_entries
        (id,entry_type,occurred_at,description,category,source,external_id,created_at)
        VALUES (?,'opening_balance',?,?, 'Opening balance','opening',?,?)''');
      entry.execute([
        id,
        occurred,
        'Opening balance · ${account['name']}',
        'opening:$accountId',
        occurred,
      ]);
      entry.dispose();
      final line = db.prepare(
        'INSERT INTO journal_lines (entry_id,account_id,debit_minor,credit_minor) VALUES (?,?,?,?)',
      );
      if (account['kind'] == 'liability') {
        line.execute([id, 'opening_equity', amountMinor, 0]);
        line.execute([id, accountId, 0, amountMinor]);
      } else {
        line.execute([id, accountId, amountMinor, 0]);
        line.execute([id, 'opening_equity', 0, amountMinor]);
      }
      line.dispose();
      final audit = db.prepare(
        '''INSERT INTO audit_events
        (id,entry_id,action,happened_at,details) VALUES (?,?, 'posted',?, '{}')''',
      );
      audit.execute([_id(), id, occurred]);
      audit.dispose();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void transfer({
    required Database db,
    required int amountMinor,
    required String fromAccount,
    required String toAccount,
    required DateTime occurredAt,
    String? note,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    if (fromAccount == toAccount) {
      throw ArgumentError('Choose two different accounts.');
    }
    final count =
        db
                .select(
                  '''SELECT COUNT(*) AS count FROM ledger_accounts
      WHERE id IN (?,?) AND is_financial_account=1''',
                  [fromAccount, toAccount],
                )
                .first['count']
            as int;
    if (count != 2) throw ArgumentError('Choose valid financial accounts.');
    final id = _id();
    db.execute('BEGIN IMMEDIATE');
    try {
      final entry = db.prepare('''INSERT INTO journal_entries
        (id,entry_type,occurred_at,description,category,note,source,created_at)
        VALUES (?,'transfer',?,'Account transfer','Transfer',?,'manual',?)''');
      entry.execute([
        id,
        occurredAt.toUtc().toIso8601String(),
        note,
        DateTime.now().toUtc().toIso8601String(),
      ]);
      entry.dispose();
      final line = db.prepare(
        'INSERT INTO journal_lines (entry_id,account_id,debit_minor,credit_minor) VALUES (?,?,?,?)',
      );
      line.execute([id, toAccount, amountMinor, 0]);
      line.execute([id, fromAccount, 0, amountMinor]);
      line.dispose();
      final audit = db.prepare(
        'INSERT INTO audit_events (id,entry_id,action,happened_at,details) VALUES (?,?,\'posted\',?,\'{}\')',
      );
      audit.execute([_id(), id, DateTime.now().toUtc().toIso8601String()]);
      audit.dispose();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<Map<String, Object?>> transactions(Database db) => db
      .select('''
    SELECT e.id,e.occurred_at,e.description,e.category,e.merchant,e.note,
      e.source,e.reversed_by,
      (SELECT debit_minor FROM journal_lines l WHERE l.entry_id=e.id AND l.debit_minor>0 LIMIT 1) AS amount_minor,
      e.entry_type,
      CASE WHEN e.entry_type='transfer' THEN 'transfer'
      WHEN e.entry_type='opening_balance' THEN 'opening'
      WHEN e.entry_type='reversal' THEN 'reversal'
      WHEN EXISTS (SELECT 1 FROM journal_lines l JOIN ledger_accounts a ON a.id=l.account_id
       WHERE l.entry_id=e.id AND a.kind='income') THEN 'income' ELSE 'expense' END AS direction
    FROM journal_entries e WHERE e.reversed_by IS NULL
    ORDER BY e.occurred_at DESC
  ''')
      .map((row) => Map<String, Object?>.from(row))
      .toList();

  Map<String, int> accountBalances(Database db) {
    final rows = db.select('''SELECT a.id,a.kind,
      COALESCE(SUM(l.debit_minor),0) AS debits,COALESCE(SUM(l.credit_minor),0) AS credits
      FROM ledger_accounts a LEFT JOIN journal_lines l ON l.account_id=a.id
      WHERE a.is_financial_account=1 GROUP BY a.id,a.kind''');
    return {
      for (final row in rows)
        row['id'] as String: _normalBalance(
          row['kind'] as String,
          row['debits'] as int,
          row['credits'] as int,
        ),
    };
  }

  String createFinancialAccount({
    required Database db,
    required String name,
    required String kind,
    required String subtype,
  }) {
    if (name.trim().isEmpty) throw ArgumentError('Account name is required.');
    if (!['asset', 'liability'].contains(kind))
      throw ArgumentError('Choose an asset or liability account.');
    final id = _id();
    final stmt = db.prepare(
      '''INSERT INTO ledger_accounts
      (id,name,kind,subtype,currency,is_financial_account,created_at) VALUES (?,?,?,?,'INR',1,?)''',
    );
    stmt.execute([
      id,
      name.trim(),
      kind,
      subtype,
      DateTime.now().toUtc().toIso8601String(),
    ]);
    stmt.dispose();
    return id;
  }

  Map<String, int> monthTotals(Database db, DateTime month) {
    final start = DateTime(month.year, month.month).toUtc();
    final end = DateTime(month.year, month.month + 1).toUtc();
    final rows = db.select(
      '''SELECT a.kind,SUM(l.debit_minor) AS debits,SUM(l.credit_minor) AS credits
      FROM journal_lines l JOIN ledger_accounts a ON a.id=l.account_id
      JOIN journal_entries e ON e.id=l.entry_id
      WHERE e.occurred_at>=? AND e.occurred_at<? AND e.reversed_by IS NULL
        AND a.kind IN ('income','expense') GROUP BY a.kind''',
      [start.toIso8601String(), end.toIso8601String()],
    );
    var income = 0;
    var expenses = 0;
    for (final row in rows) {
      if (row['kind'] == 'income') {
        income =
            ((row['credits'] as int?) ?? 0) - ((row['debits'] as int?) ?? 0);
      }
      if (row['kind'] == 'expense') {
        expenses =
            ((row['debits'] as int?) ?? 0) - ((row['credits'] as int?) ?? 0);
      }
    }
    return {
      'income': income,
      'expenses': expenses,
      'savings': income - expenses,
    };
  }

  int _normalBalance(String kind, int debits, int credits) =>
      (kind == 'asset' || kind == 'expense')
      ? debits - credits
      : credits - debits;

  String _id() =>
      '${DateTime.now().microsecondsSinceEpoch}-${DateTime.now().millisecond}';
}
