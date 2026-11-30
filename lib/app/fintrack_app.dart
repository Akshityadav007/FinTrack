import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import '../core/database/app_database.dart';
import '../core/security/app_lock.dart';
import 'planning_hub.dart';
import 'portfolio_page.dart';
import '../services/classification/classification_service.dart';
import '../services/ledger/ledger.dart';

class FinTrackApp extends StatelessWidget {
  const FinTrackApp({super.key, required this.database});
  final AppDatabase database;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FinTrack',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.system,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: AppLockGate(child: FinanceShell(database: database)),
  );

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    const accent = Color(0xFF52677F);
    final seededScheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      surface: dark ? const Color(0xFF12151A) : const Color(0xFFF5F6F8),
    );
    final scheme = dark
        ? seededScheme.copyWith(
            primary: const Color(0xFFA8C0DA),
            onPrimary: const Color(0xFF172331),
            primaryContainer: const Color(0xFF334A63),
            onPrimaryContainer: const Color(0xFFE0ECF8),
            secondary: const Color(0xFFB5C6D7),
            secondaryContainer: const Color(0xFF354656),
            onSecondaryContainer: const Color(0xFFDCE8F3),
            tertiary: const Color(0xFFC4BFDD),
            surface: const Color(0xFF121720),
            onSurface: const Color(0xFFE6EAF0),
            onSurfaceVariant: const Color(0xFFB0BAC7),
            surfaceContainerLowest: const Color(0xFF0E131A),
            surfaceContainerLow: const Color(0xFF151B24),
            surfaceContainer: const Color(0xFF1A222D),
            surfaceContainerHigh: const Color(0xFF222B37),
            surfaceContainerHighest: const Color(0xFF2B3542),
            outline: const Color(0xFF647181),
            outlineVariant: const Color(0xFF354150),
          )
        : seededScheme;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      dividerColor: dark ? const Color(0xFF354150) : const Color(0xFFE3E7EC),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF1A222D) : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: dark ? const Color(0xFF2B3745) : const Color(0xFFE9ECF0),
          ),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF1A222D) : Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(
            color: dark ? const Color(0xFF354150) : const Color(0xFFE3E7EC),
          ),
        ),
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.25,
        ),
        contentTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 14,
          height: 1.45,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF222B37) : const Color(0xFFEEF1F4),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        modalBackgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
    );
  }
}

class FinanceShell extends StatefulWidget {
  const FinanceShell({super.key, required this.database});
  final AppDatabase database;
  @override
  State<FinanceShell> createState() => _FinanceShellState();
}

class _FinanceShellState extends State<FinanceShell> {
  int _tab = 0;
  int _refresh = 0;
  bool _hideDashboardValues = false;

  void _changed() => setState(() => _refresh++);

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      DashboardPage(
        db: widget.database.raw,
        refresh: _refresh,
        onAdd: _add,
        hideValues: _hideDashboardValues,
        onToggleVisibility: () =>
            setState(() => _hideDashboardValues = !_hideDashboardValues),
        onOpenSettings: () => setState(() => _tab = 3),
      ),
      TransactionsPage(db: widget.database.raw, refresh: _refresh, onAdd: _add),
      PortfolioPage(db: widget.database.raw, refresh: _refresh),
      PlanningHub(
        db: widget.database.raw,
        refresh: _refresh,
        onChanged: _changed,
        onBack: () => setState(() => _tab = 0),
      ),
      ReportsPage(db: widget.database.raw, refresh: _refresh),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      floatingActionButton: _tab == 0 || _tab == 1
          ? FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add entry'),
            )
          : null,
      bottomNavigationBar: _tab == 3
          ? null
          : NavigationBar(
              selectedIndex: _tab == 4 ? 3 : _tab,
              onDestinationSelected: (value) =>
                  setState(() => _tab = value == 3 ? 4 : value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.grid_view_rounded),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.receipt_long_rounded),
                  label: 'Activity',
                ),
                NavigationDestination(
                  icon: Icon(Icons.show_chart_rounded),
                  label: 'Portfolio',
                ),
                NavigationDestination(
                  icon: Icon(Icons.insights_rounded),
                  label: 'Reports',
                ),
              ],
            ),
    );
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => AddEntrySheet(
        db: widget.database.raw,
        ledger: widget.database.ledger,
      ),
    );
    if (saved == true) _changed();
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.db,
    required this.refresh,
    required this.onAdd,
    required this.hideValues,
    required this.onToggleVisibility,
    required this.onOpenSettings,
  });
  final Database db;
  final int refresh;
  final VoidCallback onAdd;
  final bool hideValues;
  final VoidCallback onToggleVisibility;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger();
    final balances = ledger.accountBalances(db);
    final totals = ledger.monthTotals(db, DateTime.now());
    final accountKinds = _accountKinds(db);
    final accountAssets = balances.entries
        .where((e) => accountKinds[e.key] == 'asset' && e.value > 0)
        .fold<int>(0, (a, e) => a + e.value);
    final manualAssets =
        (db
                .select(
                  'SELECT COALESCE(SUM(value_minor),0) amount FROM manual_assets',
                )
                .first['amount']
            as int?) ??
        0;
    final holdingTotals = db
        .select(
          'SELECT COALESCE(SUM(invested_minor),0) invested,COALESCE(SUM(current_value_minor),0) current FROM investment_holdings',
        )
        .first;
    final investmentAdjustment =
        (holdingTotals['current'] as int) - (holdingTotals['invested'] as int);
    final portfolioValue = holdingTotals['current'] as int;
    final now = DateTime.now();
    final budgetMonth =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
    final budgetLimit =
        db.select(
              'SELECT COALESCE(SUM(limit_minor),0) amount FROM budgets WHERE period_month=?',
              [budgetMonth],
            ).first['amount']
            as int;
    final budgetSpent = budgetLimit == 0
        ? 0
        : db
                  .select(
                    '''SELECT COALESCE(SUM(l.debit_minor),0) amount FROM journal_entries e JOIN journal_lines l ON l.entry_id=e.id JOIN ledger_accounts a ON a.id=l.account_id JOIN budgets b ON b.category=e.category AND b.period_month=? WHERE e.occurred_at>=? AND e.occurred_at<? AND a.kind='expense' AND e.reversed_by IS NULL''',
                    [
                      budgetMonth,
                      DateTime(now.year, now.month).toUtc().toIso8601String(),
                      DateTime(
                        now.year,
                        now.month + 1,
                      ).toUtc().toIso8601String(),
                    ],
                  )
                  .first['amount']
              as int;
    final debtAccounts = balances.entries
        .where((e) => accountKinds[e.key] == 'liability')
        .fold<int>(0, (a, e) => a + e.value);
    final otherDebts =
        (db
                .select(
                  'SELECT COALESCE(SUM(outstanding_minor),0) amount FROM liabilities',
                )
                .first['amount']
            as int?) ??
        0;
    final assets = accountAssets + manualAssets + investmentAdjustment;
    final cardDebt = debtAccounts + otherDebts;
    final netWorth = assets - cardDebt;
    final income = totals['income'] ?? 0;
    final expenses = totals['expenses'] ?? 0;
    final savings = totals['savings'] ?? 0;
    final rate = income == 0 ? 0 : (savings * 100 ~/ income);
    final recent = ledger.transactions(db).take(4).toList();
    return CustomScrollView(
      key: ValueKey(refresh),
      slivers: [
        SliverAppBar(
          pinned: true,
          title: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.account_balance_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              const Text('FinTrack'),
            ],
          ),
          actions: [
            IconButton(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.settings_rounded),
              tooltip: 'Settings',
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          sliver: SliverList.list(
            children: [
              Text(
                _greeting(),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                _monthName(DateTime.now()),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              _NetWorthCard(
                netWorth: netWorth,
                assets: assets,
                liabilities: cardDebt,
                hideValues: hideValues,
                onToggleVisibility: onToggleVisibility,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'Income',
                      amount: income,
                      icon: Icons.south_west_rounded,
                      color: const Color(0xFF16865C),
                      hideValue: hideValues,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _MetricCard(
                      label: 'Spending',
                      amount: expenses,
                      icon: Icons.north_east_rounded,
                      color: const Color(0xFFB85748),
                      hideValue: hideValues,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SavingsCard(
                savings: savings,
                rate: rate,
                hideValues: hideValues,
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.show_chart_rounded),
                  title: const Text('Investment portfolio'),
                  subtitle: const Text('Current recorded valuations'),
                  trailing: Text(
                    hideValues ? '••••••' : _money(portfolioValue),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (budgetLimit > 0) ...[
                const SizedBox(height: 12),
                _BudgetUtilization(
                  spent: budgetSpent,
                  limit: budgetLimit,
                  hideValues: hideValues,
                ),
              ],
              const SizedBox(height: 26),
              _SectionHeading(
                title: 'Spending this month',
                action: 'Details',
                onTap: () =>
                    _showCategorySummary(context, db, hideValues: hideValues),
              ),
              const SizedBox(height: 12),
              _SpendingCard(db: db, hideValues: hideValues),
              const SizedBox(height: 26),
              _SectionHeading(
                title: 'Recent activity',
                action: 'See all',
                onTap: onAdd,
              ),
              const SizedBox(height: 12),
              if (recent.isEmpty)
                const _EmptyCard(
                  icon: Icons.receipt_long_rounded,
                  title: 'Your ledger starts here',
                  subtitle:
                      'Add an entry to see your cash flow and net worth update.',
                )
              else
                _ActivityList(rows: recent, hideValues: hideValues),
              const SizedBox(height: 72),
            ],
          ),
        ),
      ],
    );
  }
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({
    required this.netWorth,
    required this.assets,
    required this.liabilities,
    required this.hideValues,
    required this.onToggleVisibility,
  });
  final int netWorth, assets, liabilities;
  final bool hideValues;
  final VoidCallback onToggleVisibility;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primary,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'TOTAL NET WORTH',
                  style: TextStyle(
                    color: scheme.onPrimary.withValues(alpha: .72),
                    fontSize: 11,
                    letterSpacing: 1.25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: onToggleVisibility,
                  tooltip: hideValues ? 'Show balances' : 'Hide balances',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  icon: Icon(
                    hideValues
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 19,
                    color: scheme.onPrimary.withValues(alpha: .86),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              hideValues ? '••••••' : _money(netWorth),
              style: TextStyle(
                color: scheme.onPrimary,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.1,
              ),
            ),
            const SizedBox(height: 19),
            Row(
              children: [
                Expanded(
                  child: _MiniBalance(
                    label: 'Assets',
                    value: assets,
                    color: scheme.onPrimary,
                    hideValue: hideValues,
                  ),
                ),
                Container(
                  width: 1,
                  height: 32,
                  color: scheme.onPrimary.withValues(alpha: .2),
                ),
                Expanded(
                  child: _MiniBalance(
                    label: 'Liabilities',
                    value: liabilities,
                    color: scheme.onPrimary,
                    hideValue: hideValues,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBalance extends StatelessWidget {
  const _MiniBalance({
    required this.label,
    required this.value,
    required this.color,
    required this.hideValue,
  });
  final String label;
  final int value;
  final Color color;
  final bool hideValue;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: color.withValues(alpha: .68), fontSize: 12),
        ),
        const SizedBox(height: 4),
        Text(
          hideValue ? '••••••' : _money(value),
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ],
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.amount,
    required this.icon,
    required this.color,
    required this.hideValue,
  });
  final String label;
  final int amount;
  final IconData icon;
  final Color color;
  final bool hideValue;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            hideValue ? '••••••' : _money(amount),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}

class _SavingsCard extends StatelessWidget {
  const _SavingsCard({
    required this.savings,
    required this.rate,
    required this.hideValues,
  });
  final int savings, rate;
  final bool hideValues;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(17),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.savings_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Monthly savings',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  hideValues ? '••••••' : _money(savings),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              hideValues ? '••%' : '$rate%',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _BudgetUtilization extends StatelessWidget {
  const _BudgetUtilization({
    required this.spent,
    required this.limit,
    required this.hideValues,
  });
  final int spent;
  final int limit;
  final bool hideValues;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Budget used this month',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(hideValues ? '••%' : '${(spent * 100 ~/ limit)}%'),
            ],
          ),
          const SizedBox(height: 9),
          LinearProgressIndicator(
            value: hideValues ? null : (spent / limit).clamp(0, 1),
          ),
          const SizedBox(height: 7),
          Text(
            hideValues
                ? '•••••• used of ••••••'
                : '${_money(spent)} used of ${_money(limit)}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );
}

class _SpendingCard extends StatelessWidget {
  const _SpendingCard({required this.db, required this.hideValues});
  final Database db;
  final bool hideValues;
  @override
  Widget build(BuildContext context) {
    final start = DateTime(
      DateTime.now().year,
      DateTime.now().month,
    ).toUtc().toIso8601String();
    final end = DateTime(
      DateTime.now().year,
      DateTime.now().month + 1,
    ).toUtc().toIso8601String();
    final rows = db.select(
      '''SELECT e.category,SUM(l.debit_minor) AS total FROM journal_entries e
      JOIN journal_lines l ON l.entry_id=e.id JOIN ledger_accounts a ON a.id=l.account_id
      WHERE e.occurred_at>=? AND e.occurred_at<? AND a.kind='expense' AND l.debit_minor>0 AND e.reversed_by IS NULL
      GROUP BY e.category ORDER BY total DESC LIMIT 5''',
      [start, end],
    );
    final total = rows.fold<int>(
      0,
      (sum, row) => sum + ((row['total'] as int?) ?? 0),
    );
    if (rows.isEmpty) {
      return const _EmptyCard(
        icon: Icons.pie_chart_outline_rounded,
        title: 'No spending recorded yet',
        subtitle:
            'Your category breakdown will appear after your first expense.',
      );
    }
    final colors = [
      const Color(0xFF52677F),
      const Color(0xFF8EA4B8),
      const Color(0xFFC69A5B),
      const Color(0xFFB85748),
      const Color(0xFF7890A3),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Row(
              children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: CustomPaint(
                    painter: _DonutPainter(
                      values: rows.map((r) => r['total'] as int).toList(),
                      colors: colors,
                      background: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < rows.length && i < 4; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: colors[i],
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  rows[i]['category'] as String,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              Text(
                                hideValues
                                    ? '••••'
                                    : _money(rows[i]['total'] as int),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 13),
            Row(
              children: [
                Text(
                  'Total spent',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  hideValues ? '••••••' : _money(total),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.values,
    required this.colors,
    required this.background,
  });
  final List<int> values;
  final List<Color> colors;
  final Color background;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final base = Paint()
      ..color = background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12;
    final segment = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(8), -math.pi / 2, math.pi * 2, false, base);
    final total = values.fold<int>(0, (a, b) => a + b);
    if (total == 0) return;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = math.pi * 2 * values[i] / total;
      segment.color = colors[i % colors.length];
      canvas.drawArc(
        rect.deflate(8),
        start,
        math.max(0.0, sweep - .035),
        false,
        segment,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.values != values || old.background != background;
}

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({
    super.key,
    required this.db,
    required this.refresh,
    required this.onAdd,
  });
  final Database db;
  final int refresh;
  final VoidCallback onAdd;
  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  final _search = TextEditingController();
  String _filter = 'All';
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _editTransaction(Map<String, Object?> row) async {
    final kind = row['direction'] as String;
    if (kind != 'income' && kind != 'expense') return;
    final id = row['id'] as String;
    final accountRow = widget.db.select(
      'SELECT l.account_id FROM journal_lines l JOIN ledger_accounts a ON a.id=l.account_id WHERE l.entry_id=? AND a.is_financial_account=1 LIMIT 1',
      [id],
    ).first;
    final accounts = widget.db.select(
      "SELECT id,name FROM ledger_accounts WHERE is_financial_account=1 AND subtype!='investment' ${kind == 'income' ? "AND kind='asset'" : ''} ORDER BY name",
    );
    if (accounts.isEmpty) return;
    final amount = TextEditingController(
      text:
          '${((row['amount_minor'] as int) ~/ 100)}.${((row['amount_minor'] as int) % 100).toString().padLeft(2, '0')}',
    );
    final merchant = TextEditingController(
      text:
          (row['merchant'] as String?) ?? (row['description'] as String? ?? ''),
    );
    final note = TextEditingController(text: row['note'] as String? ?? '');
    var occurredAt =
        DateTime.tryParse(row['occurred_at'] as String? ?? '')?.toLocal() ??
        DateTime.now();
    final categories = Ledger.categories.keys
        .where(
          (c) => kind == 'income'
              ? (c == 'Salary' || c == 'Other income')
              : c != 'Salary' && c != 'Other income',
        )
        .toList();
    var category = categories.contains(row['category'])
        ? row['category'] as String
        : categories.first;
    var accountId = accounts.any((a) => a['id'] == accountRow['account_id'])
        ? accountRow['account_id'] as String
        : accounts.first['id'] as String;
    var rememberForFuture = merchant.text.trim().isNotEmpty;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Edit transaction'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: merchant,
                  onChanged: (_) => setDialog(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Merchant / description',
                  ),
                ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Amount (₹)'),
                ),
                TextField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Note'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: const Text('Transaction date'),
                  subtitle: Text(_dateLabel(occurredAt)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: occurredAt,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null)
                      setDialog(
                        () => occurredAt = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          occurredAt.hour,
                          occurredAt.minute,
                        ),
                      );
                  },
                ),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  items: categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setDialog(() => category = v ?? category),
                  decoration: const InputDecoration(labelText: 'Category'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: accountId,
                  items: accounts
                      .map(
                        (a) => DropdownMenuItem(
                          value: a['id'] as String,
                          child: Text(a['name'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setDialog(() => accountId = v ?? accountId),
                  decoration: const InputDecoration(labelText: 'Account'),
                ),
                if (merchant.text.trim().isNotEmpty)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: rememberForFuture,
                    title: const Text('Remember for this merchant'),
                    subtitle: const Text(
                      'Use this category for future matching transactions.',
                    ),
                    onChanged: (value) =>
                        setDialog(() => rememberForFuture = value ?? false),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Saving creates an audit reversal and a replacement entry.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save correction'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      try {
        Ledger().correct(
          db: widget.db,
          entryId: id,
          amountMinor: _parseMinor(amount.text) ?? 0,
          kind: kind,
          category: category,
          paymentAccount: accountId,
          occurredAt: occurredAt,
          merchant: merchant.text,
          note: note.text,
        );
        if (rememberForFuture) {
          ClassificationService().rememberCategory(
            db: widget.db,
            merchant: merchant.text,
            direction: kind,
            category: category,
          );
        }
        setState(() {});
      } catch (error) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
    amount.dispose();
    merchant.dispose();
    note.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = Ledger().transactions(widget.db);
    final query = _search.text.trim().toLowerCase();
    final rows = all.where((r) {
      final matchesType =
          _filter == 'All' ||
          (_filter == 'Income'
              ? r['direction'] == 'income'
              : r['direction'] == 'expense');
      final text = '${r['description']} ${r['category']} ${r['merchant'] ?? ''}'
          .toLowerCase();
      return matchesType && (query.isEmpty || text.contains(query));
    }).toList();
    return CustomScrollView(
      slivers: [
        const SliverAppBar(pinned: true, title: Text('Activity')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 90),
          sliver: SliverList.list(
            children: [
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search merchant or category',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 8,
                children: ['All', 'Income', 'Expenses']
                    .map(
                      (value) => ChoiceChip(
                        label: Text(value),
                        selected: _filter == value,
                        onSelected: (_) => setState(() => _filter = value),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 18),
              if (rows.isEmpty)
                _EmptyCard(
                  icon: Icons.manage_search_rounded,
                  title: query.isNotEmpty
                      ? 'No matching entries'
                      : 'No entries yet',
                  subtitle: query.isNotEmpty
                      ? 'Try a different search or filter.'
                      : 'Add your income or spending to start your ledger.',
                  action: widget.onAdd,
                )
              else
                _ActivityList(rows: rows, onTap: _editTransaction),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({
    required this.rows,
    this.onTap,
    this.hideValues = false,
  });
  final List<Map<String, Object?>> rows;
  final ValueChanged<Map<String, Object?>>? onTap;
  final bool hideValues;
  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          _ActivityRow(
            row: rows[i],
            hideValue: hideValues,
            onTap: onTap == null ? null : () => onTap!(rows[i]),
          ),
          if (i < rows.length - 1)
            Padding(
              padding: const EdgeInsets.only(left: 62),
              child: Divider(
                height: 1,
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: .5),
              ),
            ),
        ],
      ],
    ),
  );
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.row, this.onTap, this.hideValue = false});
  final Map<String, Object?> row;
  final VoidCallback? onTap;
  final bool hideValue;
  @override
  Widget build(BuildContext context) {
    final income = row['direction'] == 'income';
    final transfer = row['direction'] == 'transfer';
    final opening = row['direction'] == 'opening';
    final amount = (row['amount_minor'] as int?) ?? 0;
    final when = DateTime.tryParse(
      row['occurred_at'] as String? ?? '',
    )?.toLocal();
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: income
                    ? const Color(0xFFE4F3EB)
                    : (transfer || opening)
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : const Color(0xFFF8EAE7),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                transfer
                    ? Icons.swap_horiz_rounded
                    : opening
                    ? Icons.account_balance_rounded
                    : _categoryIcon(row['category'] as String? ?? ''),
                size: 19,
                color: income
                    ? const Color(0xFF16865C)
                    : (transfer || opening)
                    ? Theme.of(context).colorScheme.secondary
                    : const Color(0xFFB85748),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (row['merchant'] as String?)?.isNotEmpty == true
                        ? row['merchant'] as String
                        : row['description'] as String? ?? 'Entry',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${row['category']}  ·  ${_dateLabel(when)}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              hideValue
                  ? '••••••'
                  : '${income
                        ? '+'
                        : transfer
                        ? '↔ '
                        : opening
                        ? ''
                        : '−'}${_money(amount)}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: income
                    ? const Color(0xFF16865C)
                    : transfer
                    ? Theme.of(context).colorScheme.secondary
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
            if (onTap != null && (income || row['direction'] == 'expense'))
              IconButton(
                onPressed: onTap,
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Edit transaction',
              ),
          ],
        ),
      ),
    );
  }
}

class AccountsPage extends StatelessWidget {
  const AccountsPage({
    super.key,
    required this.db,
    required this.refresh,
    required this.onChanged,
  });
  final Database db;
  final int refresh;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final rows = db.select(
      'SELECT id,name,kind,subtype FROM ledger_accounts WHERE is_financial_account=1 ORDER BY CASE WHEN kind="asset" THEN 0 ELSE 1 END,name',
    );
    final balances = Ledger().accountBalances(db);
    final total = balances.entries
        .where((e) => e.key != 'card')
        .fold<int>(0, (a, e) => a + e.value);
    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          title: const Text('Accounts'),
          actions: [
            IconButton(
              onPressed: () async {
                final saved = await showDialog<bool>(
                  context: context,
                  builder: (_) => _OpeningBalanceDialog(db: db),
                );
                if (saved == true) onChanged();
              },
              icon: const Icon(Icons.add_card_rounded),
              tooltip: 'Set opening balance',
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          sliver: SliverList.list(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Available across accounts',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _money(total),
                        style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Balances are derived from posted ledger entries.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              _accountIcon(row['subtype'] as String),
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row['name'] as String,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  (row['kind'] as String).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 1,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            _money(balances[row['id']] ?? 0),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OpeningBalanceDialog extends StatefulWidget {
  const _OpeningBalanceDialog({required this.db});
  final Database db;

  @override
  State<_OpeningBalanceDialog> createState() => _OpeningBalanceDialogState();
}

class _OpeningBalanceDialogState extends State<_OpeningBalanceDialog> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late final List<Map<String, Object?>> _accounts;
  String? _accountId;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _accounts = widget.db
        .select(
          'SELECT id,name,kind FROM ledger_accounts WHERE is_financial_account=1 ORDER BY name',
        )
        .map((row) => Map<String, Object?>.from(row))
        .toList();
    if (_accounts.isNotEmpty) _accountId = _accounts.first['id'] as String;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Set opening balance'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Enter the balance you have today. This creates an audited opening entry and does not affect this month’s income or spending.',
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'Account'),
            items: _accounts
                .map(
                  (row) => DropdownMenuItem(
                    value: row['id'] as String,
                    child: Text(row['name'] as String),
                  ),
                )
                .toList(),
            onChanged: _saving
                ? null
                : (value) => setState(() => _accountId = value),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            decoration: const InputDecoration(
              labelText: 'Current balance',
              prefixText: '₹ ',
            ),
            validator: (value) => _parseMinor(value ?? '') == null
                ? 'Enter a balance greater than zero'
                : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Save balance'),
      ),
    ],
  );

  void _save() {
    if (!_form.currentState!.validate() || _accountId == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      Ledger().setOpeningBalance(
        db: widget.db,
        accountId: _accountId!,
        amountMinor: _parseMinor(_amount.text)!,
      );
      Navigator.pop(context, true);
    } catch (error) {
      setState(() {
        _saving = false;
        _error = error.toString().replaceFirst('ArgumentError: ', '');
      });
    }
  }
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.db, required this.refresh});
  final Database db;
  final int refresh;
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _period = 'Month';
  @override
  Widget build(BuildContext context) {
    final db = widget.db;
    final now = DateTime.now();
    late final DateTime startDate;
    late final DateTime endDate;
    if (_period == 'Quarter') {
      final fiscalStartYear = now.month >= 4 ? now.year : now.year - 1;
      final quarter = (now.month >= 4 ? now.month - 4 : now.month + 8) ~/ 3;
      startDate = DateTime(fiscalStartYear, 4 + quarter * 3);
      endDate = DateTime(fiscalStartYear, 7 + quarter * 3);
    } else if (_period == 'Year') {
      final fiscalStartYear = now.month >= 4 ? now.year : now.year - 1;
      startDate = DateTime(fiscalStartYear, 4);
      endDate = DateTime(fiscalStartYear + 1, 4);
    } else {
      startDate = DateTime(now.year, now.month);
      endDate = DateTime(now.year, now.month + 1);
    }
    final start = startDate.toUtc().toIso8601String();
    final end = endDate.toUtc().toIso8601String();
    final totals = _periodTotals(db, startDate, endDate);
    final previousStart = _period == 'Month'
        ? DateTime(startDate.year, startDate.month - 1)
        : _period == 'Quarter'
        ? DateTime(startDate.year, startDate.month - 3)
        : DateTime(startDate.year - 1, startDate.month);
    final previousTotals = _periodTotals(db, previousStart, startDate);
    final savings = totals['savings'] ?? 0;
    final categories = db.select(
      '''SELECT e.category,SUM(l.debit_minor) AS amount FROM journal_entries e JOIN journal_lines l ON l.entry_id=e.id JOIN ledger_accounts a ON a.id=l.account_id WHERE e.occurred_at>=? AND e.occurred_at<? AND a.kind='expense' AND e.reversed_by IS NULL GROUP BY e.category ORDER BY amount DESC''',
      [start, end],
    );
    return CustomScrollView(
      slivers: [
        const SliverAppBar(pinned: true, title: Text('Reports')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
          sliver: SliverList.list(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _period == 'Month'
                          ? _monthName(now)
                          : _period == 'Quarter'
                          ? 'FY Q${((now.month >= 4 ? now.month - 4 : now.month + 8) ~/ 3) + 1} ${startDate.year}'
                          : 'FY ${startDate.year}–${endDate.year}',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DropdownButton<String>(
                    value: _period,
                    items: const ['Month', 'Quarter', 'Year']
                        .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                        .toList(),
                    onChanged: (p) => setState(() => _period = p ?? 'Month'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ReportLine(
                label: 'Income',
                amount: totals['income'] ?? 0,
                color: const Color(0xFF16865C),
              ),
              const SizedBox(height: 9),
              _ReportLine(
                label: 'Expenses',
                amount: totals['expenses'] ?? 0,
                color: const Color(0xFFB85748),
              ),
              const SizedBox(height: 9),
              _ReportLine(
                label: 'Net savings',
                amount: savings,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Compared with previous period',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      _ComparisonLine(
                        label: 'Income',
                        current: totals['income']!,
                        previous: previousTotals['income']!,
                      ),
                      _ComparisonLine(
                        label: 'Expenses',
                        current: totals['expenses']!,
                        previous: previousTotals['expenses']!,
                      ),
                      _ComparisonLine(
                        label: 'Savings',
                        current: totals['savings']!,
                        previous: previousTotals['savings']!,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Spending by category',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (categories.isEmpty)
                const _EmptyCard(
                  icon: Icons.pie_chart_outline,
                  title: 'No expenses in this period',
                  subtitle:
                      'Imported and manual entries appear here by category.',
                ),
              for (final row in categories)
                _ReportLine(
                  label: row['category'] as String,
                  amount: row['amount'] as int,
                  color: Theme.of(context).colorScheme.primary,
                ),
              const SizedBox(height: 16),
              Text(
                'Period: current $_period · INR',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReportLine extends StatelessWidget {
  const _ReportLine({
    required this.label,
    required this.amount,
    required this.color,
  });
  final String label;
  final int amount;
  final Color color;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(17),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 34,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            _money(amount),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
          ),
        ],
      ),
    ),
  );
}

class _ComparisonLine extends StatelessWidget {
  const _ComparisonLine({
    required this.label,
    required this.current,
    required this.previous,
  });
  final String label;
  final int current;
  final int previous;
  @override
  Widget build(BuildContext context) {
    final delta = current - previous;
    final percent = previous == 0
        ? (current == 0 ? '0%' : 'New')
        : '${delta >= 0 ? '+' : ''}${(delta * 100 / previous.abs()).toStringAsFixed(1)}%';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            _money(current),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 10),
          Text(
            '$percent vs ${_money(previous)}',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

Map<String, int> _periodTotals(
  Database db,
  DateTime startDate,
  DateTime endDate,
) {
  final rows = db.select(
    '''SELECT a.kind,SUM(l.debit_minor) debits,SUM(l.credit_minor) credits FROM journal_lines l JOIN ledger_accounts a ON a.id=l.account_id JOIN journal_entries e ON e.id=l.entry_id WHERE e.occurred_at>=? AND e.occurred_at<? AND e.reversed_by IS NULL AND a.kind IN ('income','expense') GROUP BY a.kind''',
    [startDate.toUtc().toIso8601String(), endDate.toUtc().toIso8601String()],
  );
  var income = 0;
  var expenses = 0;
  for (final row in rows) {
    if (row['kind'] == 'income')
      income = ((row['credits'] as int?) ?? 0) - ((row['debits'] as int?) ?? 0);
    if (row['kind'] == 'expense')
      expenses =
          ((row['debits'] as int?) ?? 0) - ((row['credits'] as int?) ?? 0);
  }
  return {'income': income, 'expenses': expenses, 'savings': income - expenses};
}

class AddEntrySheet extends StatefulWidget {
  const AddEntrySheet({super.key, required this.db, required this.ledger});
  final Database db;
  final Ledger ledger;
  @override
  State<AddEntrySheet> createState() => _AddEntrySheetState();
}

class _AddEntrySheetState extends State<AddEntrySheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _note = TextEditingController();
  String _kind = 'expense',
      _category = 'Food & dining',
      _account = 'bank',
      _toAccount = 'investments';
  final DateTime _date = DateTime.now();
  bool _saving = false;
  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = Ledger.categories.keys
        .where(
          (c) => _kind == 'income'
              ? c == 'Salary' || c == 'Other income'
              : c != 'Salary' && c != 'Other income',
        )
        .toList();
    if (!categories.contains(_category)) _category = categories.first;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        math.max(20, MediaQuery.viewInsetsOf(context).bottom + 18),
      ),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'New entry',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Posted to your local financial ledger.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'expense',
                    label: Text('Expense'),
                    icon: Icon(Icons.north_east_rounded),
                  ),
                  ButtonSegment(
                    value: 'income',
                    label: Text('Income'),
                    icon: Icon(Icons.south_west_rounded),
                  ),
                  ButtonSegment(
                    value: 'transfer',
                    label: Text('Transfer'),
                    icon: Icon(Icons.swap_horiz_rounded),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (v) => setState(() => _kind = v.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  prefixText: '₹ ',
                  hintText: '0.00',
                ),
                validator: (v) => _parseMinor(v ?? '') == null
                    ? 'Enter a valid amount'
                    : null,
              ),
              const SizedBox(height: 12),
              if (_kind != 'transfer')
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: categories
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _category = v ?? categories.first),
                ),
              if (_kind != 'transfer') const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _account,
                decoration: InputDecoration(
                  labelText: _kind == 'transfer' ? 'From account' : 'Account',
                ),
                items: widget.db
                    .select(
                      'SELECT id,name FROM ledger_accounts WHERE is_financial_account=1',
                    )
                    .map(
                      (r) => DropdownMenuItem(
                        value: r['id'] as String,
                        child: Text(r['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _account = v ?? 'bank'),
              ),
              const SizedBox(height: 12),
              if (_kind == 'transfer')
                DropdownButtonFormField<String>(
                  initialValue: _toAccount,
                  decoration: const InputDecoration(labelText: 'To account'),
                  items: widget.db
                      .select(
                        'SELECT id,name FROM ledger_accounts WHERE is_financial_account=1',
                      )
                      .map(
                        (r) => DropdownMenuItem(
                          value: r['id'] as String,
                          child: Text(r['name'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _toAccount = v ?? 'investments'),
                ),
              if (_kind == 'transfer') const SizedBox(height: 12),
              if (_kind != 'transfer')
                TextFormField(
                  controller: _merchant,
                  decoration: const InputDecoration(
                    labelText: 'Merchant or source (optional)',
                    prefixIcon: Icon(Icons.storefront_outlined),
                  ),
                ),
              if (_kind != 'transfer') const SizedBox(height: 12),
              TextFormField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? _noop : _save,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save entry'),
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }

  void _noop() {}
  void _save() {
    if (!_form.currentState!.validate()) return;
    final minor = _parseMinor(_amount.text)!;
    setState(() => _saving = true);
    try {
      if (_kind == 'transfer') {
        widget.ledger.transfer(
          db: widget.db,
          amountMinor: minor,
          fromAccount: _account,
          toAccount: _toAccount,
          occurredAt: _date,
          note: _note.text,
        );
      } else {
        widget.ledger.post(
          db: widget.db,
          amountMinor: minor,
          kind: _kind,
          category: _category,
          paymentAccount: _account,
          occurredAt: _date,
          merchant: _merchant.text,
          note: _note.text,
        );
      }
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save entry: $e')));
    }
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      TextButton(onPressed: onTap, child: Text(action)),
    ],
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? action;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Icon(icon, size: 27, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.35,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 13),
            OutlinedButton(
              onPressed: action,
              child: const Text('Add an entry'),
            ),
          ],
        ],
      ),
    ),
  );
}

Future<void> _showCategorySummary(
  BuildContext context,
  Database db, {
  bool hideValues = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (context) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month).toUtc().toIso8601String();
    final end = DateTime(now.year, now.month + 1).toUtc().toIso8601String();
    final rows = db.select(
      '''SELECT e.category,SUM(l.debit_minor) AS total FROM journal_entries e JOIN journal_lines l ON l.entry_id=e.id JOIN ledger_accounts a ON a.id=l.account_id WHERE e.occurred_at>=? AND e.occurred_at<? AND a.kind='expense' AND e.reversed_by IS NULL GROUP BY e.category ORDER BY total DESC''',
      [start, end],
    );
    final total = rows.fold<int>(
      0,
      (sum, row) => sum + ((row['total'] as int?) ?? 0),
    );
    final scheme = Theme.of(context).colorScheme;
    final colors = [
      scheme.primary,
      const Color(0xFF8EA4B8),
      const Color(0xFFC69A5B),
      const Color(0xFFB85748),
      const Color(0xFF7890A3),
    ];
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .82,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.pie_chart_outline_rounded,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Spending breakdown',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _monthName(now),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TOTAL SPENT',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    hideValues ? '••••••' : _money(total),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'BY CATEGORY',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                letterSpacing: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No spending recorded this month yet.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              for (var i = 0; i < rows.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rows[i]['category'] as String,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            hideValues
                                ? '••••'
                                : _money(rows[i]['total'] as int),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 40,
                            child: Text(
                              hideValues
                                  ? '••%'
                                  : '${((rows[i]['total'] as int) * 100 ~/ total)}%',
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value: hideValues
                              ? 0
                              : (rows[i]['total'] as int) / total,
                          color: colors[i % colors.length],
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < rows.length - 1)
                  Divider(
                    height: 1,
                    color: scheme.outlineVariant.withValues(alpha: .45),
                  ),
              ],
          ],
        ),
      ),
    );
  },
);

int? _parseMinor(String raw) {
  final value = raw.trim();
  if (!RegExp(r'^\d{1,9}(\.\d{0,2})?$').hasMatch(value)) return null;
  final parts = value.split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null || whole <= 0) return null;
  final cents = (parts.length > 1 ? parts[1].padRight(2, '0') : '00');
  return whole * 100 + int.parse(cents);
}

Map<String, String> _accountKinds(Database db) => {
  for (final row in db.select(
    'SELECT id,kind FROM ledger_accounts WHERE is_financial_account=1',
  ))
    row['id'] as String: row['kind'] as String,
};

String _money(int minor) {
  final whole = minor.abs() ~/ 100;
  final digits = whole.toString();
  final grouped = digits.length <= 3
      ? digits
      : '${digits.substring(0, digits.length - 3).replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (_) => ',')},${digits.substring(digits.length - 3)}';
  final fraction = (minor.abs() % 100).toString().padLeft(2, '0');
  return '${minor < 0 ? '−' : ''}₹$grouped.$fraction';
}

String _monthName(DateTime date) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${months[date.month - 1]} ${date.year}';
}

String _dateLabel(DateTime? date) {
  if (date == null) return 'Date unavailable';
  final now = DateTime.now();
  if (date.year == now.year && date.month == now.month && date.day == now.day) {
    return 'Today';
  }
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${m[date.month - 1]}';
}

String _greeting() {
  final hour = DateTime.now().hour;
  return hour < 12
      ? 'Good morning'
      : hour < 17
      ? 'Good afternoon'
      : 'Good evening';
}

IconData _categoryIcon(String category) => switch (category) {
  'Food & dining' => Icons.restaurant_rounded,
  'Home & utilities' => Icons.home_rounded,
  'Transport' => Icons.directions_car_rounded,
  'Shopping' => Icons.shopping_bag_rounded,
  'Health' => Icons.favorite_rounded,
  'Salary' => Icons.payments_rounded,
  _ => Icons.receipt_long_rounded,
};
IconData _accountIcon(String subtype) => switch (subtype) {
  'cash' => Icons.payments_outlined,
  'bank' => Icons.account_balance_outlined,
  'wallet' => Icons.account_balance_wallet_outlined,
  'credit_card' => Icons.credit_card_outlined,
  'investment' => Icons.trending_up_rounded,
  _ => Icons.wallet_outlined,
};
