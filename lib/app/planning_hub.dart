import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import '../services/backup/backup_service.dart';
import '../services/backup/auto_backup_scheduler.dart';
import '../services/backup/google_drive_backup.dart';
import '../services/classification/classification_service.dart';
import '../services/ledger/ledger.dart';
import '../services/transaction_import/csv_import_service.dart';
import '../core/security/app_lock.dart';

class PlanningHub extends StatefulWidget {
  const PlanningHub({
    super.key,
    required this.db,
    required this.refresh,
    required this.onChanged,
    required this.onBack,
  });
  final Database db;
  final int refresh;
  final VoidCallback onChanged;
  final VoidCallback onBack;

  @override
  State<PlanningHub> createState() => PlanningHubState();
}

class PlanningHubState extends State<PlanningHub> {
  static const _notifications = MethodChannel('fintrack/notifications');
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) _message(e.toString());
    }
    if (mounted) {
      setState(() => _busy = false);
      widget.onChanged();
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final db = widget.db;
    final pending =
        (db
                .select(
                  "SELECT COUNT(*) n FROM transaction_candidates WHERE status='pending'",
                )
                .first['n']
            as int?) ??
        0;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: widget.onBack,
          tooltip: 'Back to Home',
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
        children: [
          if (_busy) const LinearProgressIndicator(),
          const _GroupLabel('PLAN AHEAD'),
          _ActionTile(
            icon: Icons.pie_chart_outline,
            title: 'Budgets',
            subtitle: 'Set monthly category limits',
            onTap: () => _budgets(context),
          ),
          _ActionTile(
            icon: Icons.flag_outlined,
            title: 'Savings goals',
            subtitle: 'Track targets and contributions',
            onTap: () => _goals(context),
          ),
          _ActionTile(
            icon: Icons.repeat_rounded,
            title: 'Recurring entries',
            subtitle: 'Review and post items when due',
            onTap: () => _recurring(context),
          ),
          const _GroupLabel('NET WORTH'),
          _ActionTile(
            icon: Icons.home_work_outlined,
            title: 'Assets & debts',
            subtitle: 'Record property, valuables, loans and other balances',
            onTap: () => _assetsDebts(context),
          ),
          _ActionTile(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Accounts',
            subtitle: 'View balances and add financial accounts',
            onTap: () => _accounts(context),
          ),
          const _GroupLabel('DATA & IMPORT'),
          _ActionTile(
            icon: Icons.fact_check_outlined,
            title: 'Review suggestions',
            subtitle: '$pending pending transaction${pending == 1 ? '' : 's'}',
            onTap: () => _candidates(context),
          ),
          _ActionTile(
            icon: Icons.upload_file_outlined,
            title: 'Import CSV',
            subtitle: 'Import bank transactions with duplicate detection',
            onTap: () => _run(() async {
              final result = await CsvImportService().importFile(db);
              if (result != null)
                _message(
                  'Imported ${result.imported}; duplicates ${result.duplicates}; skipped ${result.skipped}.',
                );
            }),
          ),
          const _GroupLabel('BACKUP & RECOVERY'),
          _ActionTile(
            icon: Icons.backup_outlined,
            title: 'Backup & recovery',
            subtitle: 'Google Drive, daily backups, and encrypted backup files',
            onTap: () => _backupRecovery(context),
          ),
          const _GroupLabel('PRIVACY & AUTOMATION'),
          _ActionTile(
            icon: Icons.lock_outline_rounded,
            title: 'Local data encryption',
            subtitle: 'Learn how FinTrack protects data stored on this device',
            onTap: () => _localDataProtection(context),
          ),
          _ActionTile(
            icon: Icons.notifications_active_outlined,
            title: 'Transaction notifications',
            subtitle: 'Choose sources and review encrypted local suggestions',
            onTap: () => _notificationSettings(context),
          ),
          _ActionTile(
            icon: Icons.sms_outlined,
            title: 'SMS transaction tracking',
            subtitle: 'Turn detection of new bank messages on or off',
            onTap: () => _smsTrackingSettings(context),
          ),
          _ActionTile(
            icon: Icons.auto_awesome_outlined,
            title: 'AI categorization',
            subtitle:
                'Optional Gemini merchant classification (off by default)',
            onTap: () => _aiSettings(context),
          ),
          _ActionTile(
            icon: Icons.fingerprint_rounded,
            title: 'Biometric app lock',
            subtitle:
                'Require device authentication at launch and after backgrounding',
            onTap: () => _appLockSettings(context),
          ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'FinTrack stores the ledger on this device. Notification access is optional and works only for sources you select. AI categorization stays off by default.',
                style: TextStyle(height: 1.45),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _budgets(BuildContext context) async {
    final db = widget.db;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final month = DateTime.now();
        final key =
            '${month.year}-${month.month.toString().padLeft(2, '0')}-01';
        final rows = db.select(
          '''SELECT b.id,b.category,b.limit_minor,COALESCE((SELECT SUM(l.debit_minor) FROM journal_entries e JOIN journal_lines l ON l.entry_id=e.id JOIN ledger_accounts a ON a.id=l.account_id WHERE e.category=b.category AND e.occurred_at>=? AND e.occurred_at<? AND a.kind='expense' AND e.reversed_by IS NULL),0) spent FROM budgets b WHERE b.period_month=? ORDER BY b.category''',
          [
            DateTime(month.year, month.month).toUtc().toIso8601String(),
            DateTime(month.year, month.month + 1).toUtc().toIso8601String(),
            key,
          ],
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlanSheetHeader(
                  icon: Icons.pie_chart_outline_rounded,
                  title: 'Monthly budgets',
                  subtitle: 'Set limits and see how much is already used.',
                ),
                const SizedBox(height: 8),
                if (rows.isEmpty) const Text('No budgets set yet.'),
                for (final r in rows)
                  ListTile(
                    tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    title: Text(r['category'] as String),
                    subtitle: LinearProgressIndicator(
                      value: ((r['spent'] as int) / (r['limit_minor'] as int))
                          .clamp(0, 1),
                    ),
                    trailing: Text(
                      '${_money(r['spent'] as int)} / ${_money(r['limit_minor'] as int)}',
                    ),
                    onLongPress: () {
                      db.execute('DELETE FROM budgets WHERE id=?', [r['id']]);
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                  ),
                FilledButton.icon(
                  onPressed: () async {
                    final value = await _entryDialog(
                      ctx,
                      title: 'New budget',
                      options: Ledger.categories.keys
                          .where(
                            (x) =>
                                x.contains('expenses') ||
                                !['Salary', 'Other income'].contains(x),
                          )
                          .toList(),
                    );
                    if (value == null) return;
                    final amount = _minor(value['amount']!);
                    if (amount == null) return;
                    db.execute(
                      'INSERT OR REPLACE INTO budgets(id,category,period_month,limit_minor,created_at) VALUES(?,?,?,?,?)',
                      [
                        _id(),
                        value['choice'],
                        key,
                        amount,
                        DateTime.now().toUtc().toIso8601String(),
                      ],
                    );
                    Navigator.pop(ctx);
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add budget'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _goals(BuildContext context) async {
    final db = widget.db;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final rows = db.select('SELECT * FROM goals ORDER BY created_at DESC');
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlanSheetHeader(
                  icon: Icons.flag_outlined,
                  title: 'Savings goals',
                  subtitle: 'Track progress and add contributions as you save.',
                ),
                if (rows.isEmpty)
                  const Text(
                    'Create a goal and add contributions as you save.',
                  ),
                for (final r in rows)
                  ListTile(
                    tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    title: Text(r['name'] as String),
                    subtitle: LinearProgressIndicator(
                      value:
                          ((r['current_minor'] as int) /
                                  (r['target_minor'] as int))
                              .clamp(0, 1),
                    ),
                    trailing: Text(
                      '${_money(r['current_minor'] as int)} / ${_money(r['target_minor'] as int)}',
                    ),
                    onTap: () async {
                      final value = await _entryDialog(
                        ctx,
                        title: 'Add contribution to ${r['name']}',
                      );
                      if (value == null || !ctx.mounted) return;
                      final amount = _minor(value['amount']!);
                      if (amount == null) return;
                      db.execute(
                        'UPDATE goals SET current_minor=current_minor+? WHERE id=?',
                        [amount, r['id']],
                      );
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                    onLongPress: () {
                      db.execute('DELETE FROM goals WHERE id=?', [r['id']]);
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                  ),
                FilledButton.icon(
                  onPressed: () async {
                    final v = await _entryDialog(
                      ctx,
                      title: 'New savings goal',
                    );
                    if (v == null) return;
                    final target = _minor(v['amount']!);
                    if (target == null) return;
                    db.execute(
                      'INSERT INTO goals(id,name,target_minor,current_minor,created_at) VALUES(?,?,?,0,?)',
                      [
                        _id(),
                        v['name'],
                        target,
                        DateTime.now().toUtc().toIso8601String(),
                      ],
                    );
                    Navigator.pop(ctx);
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add goal'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _assetsDebts(BuildContext context) async {
    final db = widget.db;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final assets = db.select(
          'SELECT * FROM manual_assets ORDER BY valued_at DESC',
        );
        final debts = db.select(
          'SELECT * FROM liabilities ORDER BY updated_at DESC',
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlanSheetHeader(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'Assets & debts',
                  subtitle: 'Keep an overview of balances you own and owe.',
                ),
                for (final r in assets)
                  ListTile(
                    tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    leading: const Icon(Icons.home_work_outlined),
                    title: Text(r['name'] as String),
                    subtitle: Text('Asset · ${r['kind']}'),
                    trailing: Text(_money(r['value_minor'] as int)),
                    onLongPress: () {
                      db.execute('DELETE FROM manual_assets WHERE id=?', [
                        r['id'],
                      ]);
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                  ),
                for (final r in debts)
                  ListTile(
                    tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    leading: const Icon(Icons.credit_card),
                    title: Text(r['name'] as String),
                    subtitle: Text('Debt · ${r['kind']}'),
                    trailing: Text(_money(r['outstanding_minor'] as int)),
                    onLongPress: () {
                      db.execute('DELETE FROM liabilities WHERE id=?', [
                        r['id'],
                      ]);
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _addBalance(ctx, asset: true),
                      icon: const Icon(Icons.add),
                      label: const Text('Asset'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _addBalance(ctx, asset: false),
                      icon: const Icon(Icons.add),
                      label: const Text('Debt'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _addBalance(BuildContext ctx, {required bool asset}) async {
    final v = await _entryDialog(ctx, title: asset ? 'Add asset' : 'Add debt');
    if (v == null) return;
    final amount = _minor(v['amount']!);
    if (amount == null) return;
    final now = DateTime.now().toUtc().toIso8601String();
    if (asset)
      widget.db.execute('INSERT INTO manual_assets VALUES(?,?,?,?,?,?)', [
        _id(),
        v['name'],
        v['choice'] ?? 'Other',
        amount,
        now,
        now,
      ]);
    else
      widget.db.execute('INSERT INTO liabilities VALUES(?,?,?,?,?,?,?,?)', [
        _id(),
        v['name'],
        v['choice'] ?? 'Other',
        amount,
        amount,
        null,
        null,
        now,
      ]);
    Navigator.pop(ctx);
    widget.onChanged();
  }

  Future<void> _recurring(BuildContext context) async {
    final db = widget.db;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final rows = db.select(
          'SELECT * FROM recurring_rules ORDER BY next_due',
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlanSheetHeader(
                  icon: Icons.repeat_rounded,
                  title: 'Recurring entries',
                  subtitle: 'Review scheduled items and add a monthly rule.',
                ),
                if (rows.isEmpty) const Text('No recurring rules yet.'),
                for (final r in rows)
                  ListTile(
                    tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    title: Text(r['name'] as String),
                    subtitle: Text(
                      '${r['entry_type']} · ${r['frequency']} · next ${r['next_due']}',
                    ),
                    trailing: Text(_money(r['amount_minor'] as int)),
                    onTap: () {
                      final due =
                          DateTime.tryParse(r['next_due'] as String) ??
                          DateTime.now();
                      if (due.isAfter(DateTime.now())) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('This entry is not due yet.'),
                          ),
                        );
                        return;
                      }
                      try {
                        Ledger().post(
                          db: db,
                          amountMinor: r['amount_minor'] as int,
                          kind: r['entry_type'] as String,
                          category: r['category'] as String,
                          paymentAccount: r['account_id'] as String,
                          occurredAt: due,
                          merchant: r['name'] as String,
                          source: 'recurring',
                          externalId: 'recurring:${r['id']}:$due',
                        );
                        final next = DateTime(due.year, due.month + 1, due.day);
                        db.execute(
                          'UPDATE recurring_rules SET next_due=? WHERE id=?',
                          [next.toIso8601String(), r['id']],
                        );
                        Navigator.pop(ctx);
                        widget.onChanged();
                      } catch (e) {
                        ScaffoldMessenger.of(
                          ctx,
                        ).showSnackBar(SnackBar(content: Text(e.toString())));
                      }
                    },
                    onLongPress: () {
                      db.execute('DELETE FROM recurring_rules WHERE id=?', [
                        r['id'],
                      ]);
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                  ),
                FilledButton.icon(
                  onPressed: () async {
                    final v = await _entryDialog(
                      ctx,
                      title: 'New recurring entry',
                      options: Ledger.categories.keys.toList(),
                    );
                    if (v == null || !ctx.mounted) return;
                    final amount = _minor(v['amount']!);
                    if (amount == null) return;
                    final category = v['choice'] ?? 'Food & dining';
                    final kind =
                        category.contains('income') || category == 'Salary'
                        ? 'income'
                        : 'expense';
                    db.execute(
                      """INSERT INTO recurring_rules(id,name,amount_minor,entry_type,category,account_id,frequency,next_due,active,created_at) VALUES(?,?,?,?,?,?,'monthly',?,1,?)""",
                      [
                        _id(),
                        v['name'],
                        amount,
                        kind,
                        category,
                        'bank',
                        DateTime.now().toIso8601String(),
                        DateTime.now().toUtc().toIso8601String(),
                      ],
                    );
                    Navigator.pop(ctx);
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add monthly rule'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _accounts(BuildContext context) async {
    final rows = widget.db.select(
      'SELECT id,name,kind,subtype FROM ledger_accounts WHERE is_financial_account=1 ORDER BY created_at',
    );
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.82,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Column(
              children: [
                _PlanSheetHeader(
                  icon: Icons.account_balance_outlined,
                  title: 'Financial accounts',
                  subtitle: 'View balances or add an account to your ledger.',
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      for (final r in rows)
                        ListTile(
                          tileColor: Theme.of(
                            ctx,
                          ).colorScheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                          ),
                          title: Text(r['name'] as String),
                          subtitle: Text('${r['kind']} · ${r['subtype']}'),
                          trailing: Text(
                            _money(
                              Ledger().accountBalances(widget.db)[r['id']
                                      as String] ??
                                  0,
                            ),
                          ),
                        ),
                      if (rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 22),
                          child: Center(
                            child: Text('No financial accounts yet.'),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final v = await _entryDialog(ctx, title: 'Add account');
                      if (v == null || !ctx.mounted) return;
                      Ledger().createFinancialAccount(
                        db: widget.db,
                        name: v['name']!,
                        kind: (v['choice'] ?? 'asset') == 'liability'
                            ? 'liability'
                            : 'asset',
                        subtype: 'manual',
                      );
                      Navigator.pop(ctx);
                      widget.onChanged();
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Add account'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _candidates(BuildContext context) async {
    await _run(() async {
      try {
        final notificationEvents =
            await _notifications.invokeListMethod<Map>(
              'drainNotificationEvents',
            ) ??
            [];
        final smsEvents =
            await _notifications.invokeListMethod<Map>('drainSmsEvents') ?? [];
        final events = <(Map, String, String)>[
          ...notificationEvents.map(
            (e) => (e, 'notification', 'acknowledgeNotificationEvents'),
          ),
          ...smsEvents.map((e) => (e, 'sms', 'acknowledgeSmsEvents')),
        ];
        for (final (event, source, ackMethod) in events) {
          final parsed = _parseNotice((event['text'] ?? '').toString());
          final id = (event['id'] ?? '').toString();
          if (parsed == null || id.isEmpty) {
            await _notifications.invokeMethod(ackMethod, {
              'ids': [id],
            });
            continue;
          }
          final merchant = parsed['merchant'] as String;
          final category = await ClassificationService().classify(
            db: widget.db,
            merchant: merchant,
            direction: parsed['direction'] as String,
          );
          final posted = DateTime.fromMillisecondsSinceEpoch(
            (event['postedAt'] as num).toInt(),
          ).toUtc().toIso8601String();
          widget.db.execute(
            """INSERT OR IGNORE INTO transaction_candidates(id,source,external_id,amount_minor,direction,merchant,category,occurred_at,description,confidence,status,created_at) VALUES(?,?,?,?,?,?,?,?,?,0.65,'pending',?)""",
            [
              id,
              source,
              id,
              parsed['amount'],
              parsed['direction'],
              merchant,
              category,
              posted,
              merchant,
              DateTime.now().toUtc().toIso8601String(),
            ],
          );
          await _notifications.invokeMethod(ackMethod, {
            'ids': [id],
          });
        }
      } catch (_) {}
    });
    if (!mounted) return;
    final db = widget.db;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final rows = db.select(
          "SELECT * FROM transaction_candidates WHERE status='pending' ORDER BY occurred_at DESC",
        );
        return FractionallySizedBox(
          heightFactor: 0.82,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
              child: Column(
                children: [
                  _PlanSheetHeader(
                    icon: Icons.fact_check_outlined,
                    title: 'Review suggestions',
                    subtitle: 'Check detected transactions before adding them.',
                  ),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Text(
                                'No pending suggestions. Enable notification access or SMS tracking in Settings to detect future payments.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: EdgeInsets.zero,
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final row = rows[index];
                              final merchant =
                                  (row['merchant'] as String?) ??
                                  (row['description'] as String);
                              final amount = (row['amount_minor'] as int?) ?? 0;
                              final direction = (row['direction'] ?? 'unknown')
                                  .toString();
                              final category =
                                  (row['category'] ?? 'Other expenses')
                                      .toString();
                              final source = row['source'] == 'sms'
                                  ? 'SMS message'
                                  : 'App notification';
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(15),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 42,
                                            height: 42,
                                            decoration: BoxDecoration(
                                              color: Theme.of(
                                                ctx,
                                              ).colorScheme.primaryContainer,
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            alignment: Alignment.center,
                                            child: Icon(
                                              Icons.receipt_long_outlined,
                                              color: Theme.of(
                                                ctx,
                                              ).colorScheme.onPrimaryContainer,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  merchant,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(ctx)
                                                      .textTheme
                                                      .titleMedium
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '$source · ${direction == 'income' ? 'Income' : 'Expense'} · $category',
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(
                                                    ctx,
                                                  ).textTheme.bodySmall,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        _money(amount),
                                        style: Theme.of(ctx)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () =>
                                                  _dismissCandidate(ctx, row),
                                              icon: const Icon(
                                                Icons.close_rounded,
                                              ),
                                              label: const Text('Dismiss'),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: FilledButton.icon(
                                              onPressed: () =>
                                                  _approveCandidate(ctx, row),
                                              icon: const Icon(
                                                Icons.check_rounded,
                                              ),
                                              label: const Text('Add entry'),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _dismissCandidate(BuildContext ctx, Map<String, Object?> row) {
    widget.db.execute(
      "UPDATE transaction_candidates SET status='dismissed' WHERE id=?",
      [row['id']],
    );
    Navigator.pop(ctx);
    widget.onChanged();
  }

  void _approveCandidate(BuildContext ctx, Map<String, Object?> row) {
    try {
      Ledger().post(
        db: widget.db,
        amountMinor: row['amount_minor'] as int,
        kind: row['direction'] as String,
        category: (row['category'] as String?) ?? 'Other expenses',
        paymentAccount: 'bank',
        occurredAt:
            DateTime.tryParse((row['occurred_at'] as String?) ?? '') ??
            DateTime.now(),
        merchant: row['merchant'] as String?,
        source: row['source'] as String? ?? 'notification',
        externalId: 'candidate:${row['id']}',
      );
      widget.db.execute(
        "UPDATE transaction_candidates SET status='approved' WHERE id=?",
        [row['id']],
      );
    } catch (error) {
      ScaffoldMessenger.of(
        ctx,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
      return;
    }
    Navigator.pop(ctx);
    widget.onChanged();
  }

  Future<void> _notificationSettings(BuildContext context) async {
    var enabled = false;
    List<Map> sources = [];
    List<String> selected = [];
    try {
      enabled =
          await _notifications.invokeMethod<bool>(
            'notificationAccessEnabled',
          ) ??
          false;
      sources =
          await _notifications.invokeListMethod<Map>(
            'getNotificationSources',
          ) ??
          [];
      selected =
          await _notifications.invokeListMethod<String>(
            'getMonitoredPackages',
          ) ??
          [];
    } catch (_) {}
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlanSheetHeader(
                  icon: Icons.notifications_active_outlined,
                  title: 'Transaction notifications',
                  subtitle: 'Choose which apps can provide transaction alerts.',
                ),
                Text(
                  enabled
                      ? 'Notification access is enabled.'
                      : 'Enable access in Android settings to discover sources.',
                ),
                const SizedBox(height: 8),
                for (final source in sources)
                  CheckboxListTile(
                    tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    value: selected.contains(source['packageName']),
                    title: Text('${source['label']}'),
                    subtitle: Text('${source['packageName']}'),
                    onChanged: (value) => setSheet(() {
                      final package = source['packageName'] as String;
                      if (value == true) {
                        selected.add(package);
                      } else {
                        selected.remove(package);
                      }
                    }),
                  ),
                FilledButton(
                  onPressed: () async {
                    try {
                      await _notifications.invokeMethod(
                        'setMonitoredPackages',
                        {'packages': selected},
                      );
                      if (!enabled) {
                        await _notifications.invokeMethod(
                          'openNotificationSettings',
                        );
                      }
                    } catch (_) {}
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Text(
                    enabled
                        ? 'Save selected sources'
                        : 'Open notification access',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _smsTrackingSettings(BuildContext context) async {
    var enabled = false;
    var permissionGranted = false;
    try {
      enabled =
          await _notifications.invokeMethod<bool>('smsTrackingEnabled') ??
          false;
      permissionGranted =
          await _notifications.invokeMethod<bool>('smsPermissionGranted') ??
          false;
    } on PlatformException catch (error) {
      if (context.mounted)
        _message(error.message ?? 'SMS tracking settings are unavailable.');
      return;
    } on MissingPluginException {
      if (context.mounted)
        _message('SMS tracking settings are available on Android only.');
      return;
    }
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PlanSheetHeader(
                  icon: Icons.sms_outlined,
                  title: 'SMS transaction tracking',
                  subtitle:
                      'Choose whether FinTrack detects new bank messages.',
                ),
                const SizedBox(height: 8),
                Text(
                  'When on, FinTrack checks new incoming messages for transaction alerts. It does not scan your message history.',
                  style: Theme.of(
                    ctx,
                  ).textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  tileColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  value: enabled,
                  title: const Text('Allow transaction detection'),
                  subtitle: Text(enabled ? 'On' : 'Off'),
                  onChanged: (value) async {
                    if (!value) {
                      try {
                        await _notifications.invokeMethod(
                          'setSmsTrackingEnabled',
                          {'enabled': false},
                        );
                        if (ctx.mounted) setSheet(() => enabled = false);
                      } catch (error) {
                        if (ctx.mounted)
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(error.toString())),
                          );
                      }
                      return;
                    }
                    try {
                      var granted = permissionGranted;
                      if (!granted) {
                        granted =
                            await _notifications.invokeMethod<bool>(
                              'requestSmsPermission',
                            ) ??
                            false;
                        permissionGranted = granted;
                      }
                      if (granted) {
                        await _notifications.invokeMethod(
                          'setSmsTrackingEnabled',
                          {'enabled': true},
                        );
                        if (ctx.mounted) setSheet(() => enabled = true);
                      } else if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('SMS permission was not granted.'),
                          ),
                        );
                      }
                    } on PlatformException catch (error) {
                      if (ctx.mounted)
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                              error.message ?? 'Could not update SMS tracking.',
                            ),
                          ),
                        );
                    }
                  },
                ),
                if (permissionGranted)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Turning this switch off stops FinTrack processing new SMS alerts. Android keeps the permission until you revoke it here:',
                          style: Theme.of(
                            ctx,
                          ).textTheme.bodySmall?.copyWith(height: 1.4),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _notifications.invokeMethod('openAppPermissions'),
                          icon: const Icon(Icons.security_outlined),
                          label: const Text('Manage Android permission'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _aiSettings(BuildContext context) async {
    final service = ClassificationService();
    var enabled = await service.enabled;
    final controller = TextEditingController(text: await service.apiKey ?? '');
    var checkingKey = false;
    String? keyError;
    if (!context.mounted) {
      controller.dispose();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('AI categorization'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  value: enabled,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable optional AI'),
                  subtitle: const Text(
                    'Only the merchant label is sent. FinTrack falls back to offline rules.',
                  ),
                  onChanged: checkingKey
                      ? null
                      : (value) => setDialog(() {
                          enabled = value;
                          keyError = null;
                        }),
                ),
                if (enabled)
                  TextField(
                    controller: controller,
                    obscureText: true,
                    enabled: !checkingKey,
                    onChanged: (_) {
                      if (keyError != null) {
                        setDialog(() => keyError = null);
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Gemini API key',
                    ),
                  ),
                if (keyError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            keyError!,
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'External AI providers may retain prompts under their own terms. Use this only if you accept sending merchant names for classification.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: checkingKey ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: checkingKey
                  ? null
                  : () async {
                      if (!enabled) {
                        await service.configure(enabled: false);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) _message('Gemini categorization is off.');
                        return;
                      }
                      setDialog(() {
                        checkingKey = true;
                        keyError = null;
                      });
                      try {
                        await service.validateApiKey(controller.text);
                        await service.configure(
                          enabled: true,
                          key: controller.text,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          _message('Gemini API key verified and saved.');
                        }
                      } catch (error) {
                        if (ctx.mounted) {
                          setDialog(() {
                            checkingKey = false;
                            keyError = error is GeminiApiKeyException
                                ? error.message
                                : 'The key could not be verified or saved. Try again.';
                          });
                        }
                      }
                    },
              child: checkingKey
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(enabled ? 'Test & Save' : 'Turn off'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  Future<void> _localDataProtection(BuildContext context) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Local data encryption'),
      content: const Text(
        'FinTrack keeps its ledger on this device. The database key is stored in Android secure storage, and SMS suggestions are encrypted while queued. Encryption is always on; there is no separate switch to configure.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _backupRecovery(BuildContext context) async {
    final scheduled = await AutoBackupScheduler.isEnabled;
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _PlanSheetHeader(
                  icon: Icons.backup_outlined,
                  title: 'Backup & recovery',
                  subtitle:
                      'Backups are encrypted automatically using your Google account.',
                ),
                _ActionTile(
                  icon: Icons.cloud_upload_outlined,
                  title: 'Back up to Google Drive',
                  subtitle: 'Sign in and save an encrypted backup to Drive',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _googleDriveBackup(context);
                  },
                ),
                _ActionTile(
                  icon: Icons.cloud_download_outlined,
                  title: 'Restore from Google Drive',
                  subtitle:
                      'Choose a backup; same-account decryption is automatic',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _restoreGoogleDrive(context);
                  },
                ),
                _ActionTile(
                  icon: Icons.schedule_send_outlined,
                  title: scheduled
                      ? 'Daily backup is on'
                      : 'Set up daily backup',
                  subtitle: scheduled
                      ? 'Tap to manage or turn it off'
                      : 'Runs when Android and network conditions allow',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _scheduledBackup(context);
                  },
                ),
                _ActionTile(
                  icon: Icons.folder_open_outlined,
                  title: 'Backup files',
                  subtitle: 'Import or export an encrypted file',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _backupFileOptions(context);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _backupFileOptions(BuildContext context) async {
    final action = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Encrypted backup file'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, false),
            child: const ListTile(
              leading: Icon(Icons.save_alt_outlined),
              title: Text('Export backup file'),
              subtitle: Text('Save a .ftbackup file'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, true),
            child: const ListTile(
              leading: Icon(Icons.file_open_outlined),
              title: Text('Restore backup file'),
              subtitle: Text('Open a .ftbackup file'),
            ),
          ),
        ],
      ),
    );
    if (action == null || !context.mounted) return;
    await _passphrase(context, restore: action);
  }

  Future<String?> _askRecoveryPassphrase(
    BuildContext context, {
    String? explanation,
  }) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backup recovery key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              explanation ??
                  'This passphrase encrypts the backup file. You will need the same passphrase to restore it.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Recovery passphrase (12+ characters)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _googleDriveBackup(BuildContext context) async {
    await _run(() async {
      final drive = GoogleDriveBackup();
      final account = await drive.connect();
      if (account == null || !context.mounted) return;

      final snapshot = await BackupService().createDriveSnapshot(widget.db);
      await drive.uploadAccountEncryptedBackup(snapshot);
      _message('Encrypted backup saved to Google Drive.');
    });
  }

  Future<void> _restoreGoogleDrive(BuildContext context) async {
    final service = GoogleDriveBackup();
    List<Map<String, String>> backups;
    try {
      backups = await service.listBackups();
    } catch (error) {
      if (context.mounted) _message(error.toString());
      return;
    }
    if (backups.isEmpty) {
      if (context.mounted)
        _message('No FinTrack backups were found in this Google account.');
      return;
    }
    if (!context.mounted) return;
    final selected = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose a Drive backup'),
        children: [
          for (final item in backups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, item),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item['name'] ?? 'FinTrack backup'),
                subtitle: Text(item['createdTime'] ?? 'Date unavailable'),
              ),
            ),
        ],
      ),
    );
    if (selected == null || !context.mounted) return;
    await _run(() async {
      final downloaded = await service.download(selected['id']!);
      final data = await service.decryptBackup(downloaded);
      final backupService = BackupService();
      String? passphrase;
      if (backupService.requiresPassphrase(data)) {
        final previousPassphrase =
            await AutoBackupScheduler.previousRecoveryPassphrase;
        if (previousPassphrase != null) {
          try {
            await backupService.restoreFromBytes(
              widget.db,
              previousPassphrase,
              data,
            );
            _message('Older backup restored using its saved recovery key.');
            return;
          } catch (_) {
            // This backup may have been created with a different phrase.
          }
        }
        passphrase = await _askRecoveryPassphrase(
          context,
          explanation:
              'This older backup was encrypted with a recovery passphrase. Enter the same passphrase used when it was created.',
        );
        if (passphrase == null || !context.mounted) return;
      }
      await backupService.restoreFromBytes(widget.db, passphrase, data);
      _message('Backup restored from Google Drive.');
    });
  }

  Future<void> _scheduledBackup(BuildContext context) async {
    final enabled = await AutoBackupScheduler.isEnabled;
    if (!context.mounted) return;

    if (enabled) {
      final disable = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Daily backup is on'),
          content: const Text(
            'FinTrack encrypts Drive backups with a key stored in this app’s private Google Drive data. Local copies use a separate Android secure-storage key.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep on'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Turn off'),
            ),
          ],
        ),
      );
      if (disable != true) return;
      await _run(() async {
        await AutoBackupScheduler.disable();
        _message('Daily backup turned off.');
      });
      return;
    }

    await _run(() async {
      final drive = GoogleDriveBackup();
      final account = await drive.connect();
      if (account == null || !context.mounted) {
        if (context.mounted) _message('Google sign-in was canceled.');
        return;
      }

      final snapshot = await BackupService().createDriveSnapshot(widget.db);
      await drive.uploadAccountEncryptedBackup(snapshot);
      await AutoBackupScheduler.enable();
      _message('Encrypted backup saved to Drive. Daily backups are scheduled.');
    });
  }

  Future<void> _appLockSettings(BuildContext context) async {
    var enabled = await AppLockService.readEnabled();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Biometric app lock'),
          content: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: enabled,
            title: const Text('Lock FinTrack'),
            subtitle: const Text(
              'Uses your device biometrics or screen lock. No biometric data leaves Android.',
            ),
            onChanged: (value) => setDialog(() => enabled = value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final saved = await AppLockService.configure(enabled);
                  if (!saved && ctx.mounted)
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Authentication was canceled. App lock was not changed.',
                        ),
                      ),
                    );
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (error) {
                  if (ctx.mounted)
                    ScaffoldMessenger.of(
                      ctx,
                    ).showSnackBar(SnackBar(content: Text(error.toString())));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _passphrase(
    BuildContext context, {
    required bool restore,
  }) async {
    final ctrl = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          restore ? 'Restore encrypted backup' : 'Create encrypted backup',
        ),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Recovery passphrase (12+ characters)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(restore ? 'Choose backup' : 'Save backup'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (pass == null) return;
    await _run(() async {
      final service = BackupService();
      if (restore) {
        await service.restoreFromDrive(widget.db, pass);
        _message('Backup restored.');
      } else {
        final path = await service.exportToDrive(widget.db, pass);
        if (path != null) _message('Encrypted backup saved.');
      }
    });
  }

  Future<Map<String, String>?> _entryDialog(
    BuildContext context, {
    required String title,
    List<String>? options,
  }) async {
    final name = TextEditingController(), amount = TextEditingController();
    String? choice = options?.first;
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(
                    labelText: options == null ? 'Name' : 'Name (optional)',
                  ),
                ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Amount (₹)'),
                ),
                if (options != null)
                  DropdownButtonFormField<String>(
                    value: choice,
                    items: options
                        .map((x) => DropdownMenuItem(value: x, child: Text(x)))
                        .toList(),
                    onChanged: (v) => setState(() => choice = v),
                    decoration: const InputDecoration(
                      labelText: 'Category / type',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'name': name.text.trim().isEmpty ? title : name.text.trim(),
                'amount': amount.text.trim(),
                'choice': choice ?? '',
              }),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    amount.dispose();
    return result;
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 9),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class _PlanSheetHeader extends StatelessWidget {
  const _PlanSheetHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: colors.onPrimaryContainer, size: 23),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: colors.onPrimaryContainer, size: 21),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

int? _minor(String raw) {
  final s = raw.trim();
  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  return int.parse(p[0]) * 100 +
      (p.length > 1 ? int.parse(p[1].padRight(2, '0')) : 0);
}

String _money(int v) =>
    '₹${(v.abs() ~/ 100).toString()}${(v.abs() % 100).toString().padLeft(2, '0')}';
String _id() => DateTime.now().microsecondsSinceEpoch.toString();
Map<String, Object?>? _parseNotice(String text) {
  final low = text.toLowerCase();
  if (RegExp(
    r'\botp\b|declined|failed|unsuccessful|balance|available balance',
  ).hasMatch(low))
    return null;
  final amount = RegExp(
    r'(?:₹|rs\.?\s*|inr\s*)([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  ).firstMatch(text);
  if (amount == null) return null;
  final minor = _minor(amount.group(1)!.replaceAll(',', ''));
  if (minor == null || minor <= 0) return null;
  final merchant =
      RegExp(
        r'(?:at|to|@)\s+([\w &.-]{2,40})',
        caseSensitive: false,
      ).firstMatch(text)?.group(1)?.trim() ??
      'Payment';
  final direction =
      RegExp(r'credited|received|deposit', caseSensitive: false).hasMatch(text)
      ? 'income'
      : 'expense';
  return {'amount': minor, 'merchant': merchant, 'direction': direction};
}
