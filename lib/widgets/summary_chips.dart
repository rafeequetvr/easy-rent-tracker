import 'package:flutter/material.dart';
import '../models/tenant.dart';

class MonthSummary {
  int expected = 0;
  int prevDue = 0;
  int collected = 0;
  int overdue = 0;
  int upcoming = 0;
  int expenses = 0;
  int depHeld = 0;
  int depPending = 0;
  List<Tenant> overdueList = [];

  int get net => collected - expenses;
}

class BreakdownLine {
  final String label;
  final String? subtitle;
  final int amount;
  final String? valueText;
  final Color? color;
  final bool isNegative;
  final bool isTotal;

  const BreakdownLine(
    this.label,
    this.amount, {
    this.subtitle,
    this.valueText,
    this.color,
    this.isNegative = false,
    this.isTotal = false,
  });
}

class SummaryBreakdownData {
  final String title;
  final String formula;
  final int total;
  final String? totalText;
  final Color color;
  final List<BreakdownLine> splitLines;
  final List<BreakdownLine> items;
  final String? note;

  const SummaryBreakdownData({
    required this.title,
    required this.formula,
    required this.total,
    this.totalText,
    required this.color,
    this.splitLines = const [],
    this.items = const [],
    this.note,
  });
}

String _rs(int v, {bool isSub = false}) {
  if (v < 0) return '-₹${-v}';
  return isSub && v > 0 ? '-₹$v' : '₹$v';
}

void showSummaryBreakdown(BuildContext context, SummaryBreakdownData data) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: isDark ? const Color(0xFF1E1E24) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final maxH = MediaQuery.of(ctx).size.height * 0.78;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      data.title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    data.totalText ?? _rs(data.total),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: data.color,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: data.color.withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.functions, size: 17, color: data.color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        data.formula,
                        style: const TextStyle(fontSize: 12, height: 1.3),
                      ),
                    ),
                  ],
                ),
              ),
              if (data.splitLines.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white10 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      for (final line in data.splitLines) ...[
                        if (line.isTotal) const Divider(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  line.label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: line.isTotal
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                line.valueText ??
                                    _rs(line.amount, isSub: line.isNegative),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: line.isTotal
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: line.color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (data.items.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Breakdown (${data.items.length})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: data.items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final item = data.items[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.label,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (item.subtitle != null &&
                                      item.subtitle!.isNotEmpty)
                                    Text(
                                      item.subtitle!,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              item.valueText ??
                                  _rs(item.amount, isSub: item.isNegative),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: item.color ?? data.color,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ] else if (data.splitLines.isEmpty) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      'ഈ വിഭാഗത്തിൽ എൻട്രികൾ ഒന്നുമില്ല.',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey),
                    ),
                  ),
                ),
              ],
              if (data.note != null && data.note!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  data.note!,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class SummaryChips extends StatelessWidget {
  final MonthSummary summary;
  final int? occupiedBeds;
  final int? totalBeds;
  final void Function(String metric)? onTapChip;

  const SummaryChips({
    super.key,
    required this.summary,
    this.occupiedBeds,
    this.totalBeds,
    this.onTapChip,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget chip(String key, String label, String value, Color color) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: color.withValues(alpha: isDark ? 0.18 : 0.09),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTapChip == null ? null : () => onTapChip!(key),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.32)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                        ),
                      ),
                      if (onTapChip != null) ...[
                        const SizedBox(width: 3),
                        Icon(Icons.info_outline, size: 11, color: color),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    const blue = Color(0xFF2563EB);
    const green = Color(0xFF15803D);
    const red = Color(0xFFDC2626);
    const amber = Color(0xFFD97706);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          if (occupiedBeds != null && totalBeds != null)
            chip('occupancy', 'Occupancy', '$occupiedBeds/$totalBeds', blue),
          chip('expected', 'Expected', _rs(summary.expected), blue),
          if (summary.prevDue > 0)
            chip('prevDue', 'Prev Due', _rs(summary.prevDue), amber),
          chip('collected', 'Collected', _rs(summary.collected), green),
          chip('overdue', 'Overdue', _rs(summary.overdue), red),
          chip('upcoming', 'Not Yet Due', _rs(summary.upcoming), amber),
          chip('expenses', 'Expenses', _rs(summary.expenses), red),
          chip('net', 'Net Profit', _rs(summary.net),
              summary.net >= 0 ? green : red),
          chip('depHeld', 'Deposits', _rs(summary.depHeld), Colors.teal),
          if (summary.depPending > 0)
            chip('depPending', 'Dep Pending', _rs(summary.depPending), amber),
        ],
      ),
    );
  }
}
