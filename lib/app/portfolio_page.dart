import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import '../services/ledger/ledger.dart';

class PortfolioPage extends StatefulWidget {
  const PortfolioPage({super.key, required this.db, required this.refresh});
  final Database db;
  final int refresh;

  @override
  State<PortfolioPage> createState() => _PortfolioPageState();
}

class _PortfolioPageState extends State<PortfolioPage> {
  Database get db => widget.db;
  List<Map<String, Object?>> get holdings => db
      .select(
        'SELECT * FROM investment_holdings ORDER BY current_value_minor DESC',
      )
      .map((r) => Map<String, Object?>.from(r))
      .toList();

  @override
  Widget build(BuildContext context) {
    final rows = holdings;
    final current = rows.fold<int>(
      0,
      (sum, r) => sum + (r['current_value_minor'] as int),
    );
    final invested = rows.fold<int>(
      0,
      (sum, r) => sum + (r['invested_minor'] as int),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Portfolio'),
        actions: [
          IconButton(
            onPressed: _addPosition,
            icon: const Icon(Icons.add),
            tooltip: 'Buy investment',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Card(
            color: Theme.of(context).colorScheme.primary,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PORTFOLIO VALUE',
                    style: TextStyle(
                      color: Theme.of(
                        context,
                      ).colorScheme.onPrimary.withValues(alpha: .7),
                      fontSize: 11,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _money(current),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Invested ${_money(invested)} · ${current - invested >= 0 ? '+' : ''}${_money(current - invested)} change',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Holdings',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                onPressed: _addPosition,
                icon: const Icon(Icons.add),
                label: const Text('Buy'),
              ),
            ],
          ),
          if (rows.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(22),
                child: Text(
                  'Add a holding to track quantity, invested amount and current valuation.',
                ),
              ),
            ),
          for (final r in rows)
            Card(
              margin: const EdgeInsets.only(bottom: 9),
              child: ExpansionTile(
                leading: const CircleAvatar(child: Icon(Icons.show_chart)),
                title: Text(
                  r['name'] as String,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${r['symbol'] ?? r['kind']} · ${_quantity(r['quantity_micros'] as int)}',
                ),
                trailing: Text(
                  _money(r['current_value_minor'] as int),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Invested\n${_money(r['invested_minor'] as int)}',
                              ),
                            ),
                            Expanded(
                              child: Text(
                                'Gain / loss\n${_money((r['current_value_minor'] as int) - (r['invested_minor'] as int))}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () => _buyMore(r),
                              child: const Text('Buy more'),
                            ),
                            OutlinedButton(
                              onPressed: () => _sell(r),
                              child: const Text('Sell'),
                            ),
                            OutlinedButton(
                              onPressed: () => _valuation(r),
                              child: const Text('Update value'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'Investment records use the investment account and balanced transfer journal. Market values are manual and should be refreshed by you.',
          ),
        ],
      ),
    );
  }

  Future<void> _addPosition() async {
    final v = await _dialog(title: 'Buy investment', quantity: true);
    if (v == null) return;
    final amount = _minor(v['amount'] ?? '');
    final qty = _qty(v['quantity'] ?? '');
    if (amount == null || qty == null) return;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      Ledger().transfer(
        db: db,
        amountMinor: amount,
        fromAccount: 'bank',
        toAccount: 'investments',
        occurredAt: DateTime.now(),
        note: 'Buy ${v['name']}',
      );
      db.execute(
        'INSERT INTO investment_holdings(id,name,symbol,kind,quantity_micros,invested_minor,current_value_minor,updated_at) VALUES(?,?,?,?,?,?,?,?)',
        [id, v['name'], v['symbol'], v['kind'], qty, amount, amount, now],
      );
      db.execute(
        'INSERT INTO investment_trades(id,holding_id,side,quantity_micros,amount_minor,occurred_at) VALUES(?,?,\'buy\',?,?,?)',
        ['$id-trade', id, qty, amount, now],
      );
    } catch (_) {
      rethrow;
    }
    if (mounted) setState(() {});
  }

  Future<void> _buyMore(Map<String, Object?> row) async {
    final v = await _dialog(title: 'Buy more · ${row['name']}', quantity: true);
    if (v == null) return;
    final amount = _minor(v['amount'] ?? '');
    final qty = _qty(v['quantity'] ?? '');
    if (amount == null || qty == null) return;
    final now = DateTime.now().toUtc().toIso8601String();
    Ledger().transfer(
      db: db,
      amountMinor: amount,
      fromAccount: 'bank',
      toAccount: 'investments',
      occurredAt: DateTime.now(),
      note: 'Buy ${row['name']}',
    );
    db.execute(
      'UPDATE investment_holdings SET quantity_micros=quantity_micros+?,invested_minor=invested_minor+?,current_value_minor=current_value_minor+?,updated_at=? WHERE id=?',
      [qty, amount, amount, now, row['id']],
    );
    db.execute(
      'INSERT INTO investment_trades(id,holding_id,side,quantity_micros,amount_minor,occurred_at) VALUES(?,?,\'buy\',?,?,?)',
      ['${DateTime.now().microsecondsSinceEpoch}', row['id'], qty, amount, now],
    );
    if (mounted) setState(() {});
  }

  Future<void> _sell(Map<String, Object?> row) async {
    final q = TextEditingController(
      text: _quantity(row['quantity_micros'] as int),
    );
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sell ${row['name']}'),
        content: TextField(
          controller: q,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Quantity (up to ${_quantity(row['quantity_micros'] as int)})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, q.text),
            child: const Text('Sell at current value'),
          ),
        ],
      ),
    );
    q.dispose();
    if (answer == null) return;
    final micros = _qty(answer);
    final totalQty = row['quantity_micros'] as int;
    if (micros == null || micros > totalQty) return;
    final ratio = micros / totalQty;
    final amount = ((row['current_value_minor'] as int) * ratio).round();
    final cost = ((row['invested_minor'] as int) * ratio).round();
    final now = DateTime.now().toUtc().toIso8601String();
    Ledger().transfer(
      db: db,
      amountMinor: amount,
      fromAccount: 'investments',
      toAccount: 'bank',
      occurredAt: DateTime.now(),
      note: 'Sell ${row['name']}',
    );
    db.execute(
      'UPDATE investment_holdings SET quantity_micros=quantity_micros-?,invested_minor=invested_minor-?,current_value_minor=current_value_minor-?,updated_at=? WHERE id=?',
      [micros, cost, amount, now, row['id']],
    );
    db.execute(
      'INSERT INTO investment_trades(id,holding_id,side,quantity_micros,amount_minor,occurred_at) VALUES(?,?,\'sell\',?,?,?)',
      [
        '${DateTime.now().microsecondsSinceEpoch}',
        row['id'],
        micros,
        amount,
        now,
      ],
    );
    if (mounted) setState(() {});
  }

  Future<void> _valuation(Map<String, Object?> row) async {
    final v = await _dialog(
      title: 'Update value · ${row['name']}',
      quantity: false,
      initial: (row['current_value_minor'] as int).toString(),
    );
    if (v == null) return;
    final amount = _minor(v['amount'] ?? '');
    if (amount == null) return;
    final now = DateTime.now().toUtc().toIso8601String();
    db.execute(
      'UPDATE investment_holdings SET current_value_minor=?,updated_at=? WHERE id=?',
      [amount, now, row['id']],
    );
    db.execute(
      'INSERT INTO investment_trades(id,holding_id,side,quantity_micros,amount_minor,occurred_at) VALUES(?,?,\'valuation\',0,?,?)',
      ['${DateTime.now().microsecondsSinceEpoch}', row['id'], amount, now],
    );
    if (mounted) setState(() {});
  }

  Future<Map<String, String>?> _dialog({
    required String title,
    required bool quantity,
    String initial = '',
  }) async {
    final name = TextEditingController(),
        symbol = TextEditingController(),
        amount = TextEditingController(text: initial),
        qty = TextEditingController();
    String kind = 'Stock';
    final v = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (quantity) ...[
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Holding name',
                    ),
                  ),
                  TextField(
                    controller: symbol,
                    decoration: const InputDecoration(
                      labelText: 'Symbol (optional)',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: kind,
                    items:
                        const [
                              'Stock',
                              'ETF',
                              'Mutual fund',
                              'Gold',
                              'Fixed deposit',
                              'Other',
                            ]
                            .map(
                              (s) => DropdownMenuItem(value: s, child: Text(s)),
                            )
                            .toList(),
                    onChanged: (v) => setDialog(() => kind = v ?? kind),
                    decoration: const InputDecoration(labelText: 'Type'),
                  ),
                ],
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: quantity
                        ? 'Investment amount (₹)'
                        : 'Current value (₹)',
                  ),
                ),
                if (quantity)
                  TextField(
                    controller: qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Quantity'),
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
                'symbol': symbol.text.trim(),
                'kind': kind,
                'amount': amount.text.trim(),
                'quantity': qty.text.trim(),
              }),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    symbol.dispose();
    amount.dispose();
    qty.dispose();
    return v;
  }
}

String _money(int amount) {
  final n = amount.abs();
  final major = n ~/ 100;
  final s = major.toString();
  final group = s.length <= 3
      ? s
      : '${s.substring(0, s.length - 3).replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (_) => ',')},${s.substring(s.length - 3)}';
  return '${amount < 0 ? '−' : ''}₹$group.${(n % 100).toString().padLeft(2, '0')}';
}

String _quantity(int micros) => (micros / 1000000)
    .toStringAsFixed(4)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');
int? _minor(String value) {
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value)) return null;
  final p = value.split('.');
  return int.parse(p[0]) * 100 +
      (p.length > 1 ? int.parse(p[1].padRight(2, '0')) : 0);
}

int? _qty(String value) {
  if (!RegExp(r'^\d+(\.\d{1,6})?$').hasMatch(value)) return null;
  final p = value.split('.');
  return int.parse(p[0]) * 1000000 +
      (p.length > 1 ? int.parse(p[1].padRight(6, '0')) : 0);
}
