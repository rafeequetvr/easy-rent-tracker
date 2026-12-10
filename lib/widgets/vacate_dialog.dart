import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models/room.dart';
import '../models/tenant.dart';

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _red = Color(0xFFDC2626);
const _purple = Color(0xFF7C3AED);

class VacateSettlementDialog extends StatefulWidget {
  final RoomModel room;
  final Tenant tenant;
  final String partnerName;
  final DateTime initialVacateDate;
  final DateTime Function(Tenant t, DateTime refDate) getLastDueDate;
  final Map<String, dynamic> Function(Tenant t, DateTime vDate,
      {DateTime? customFrom}) computeCalc;
  final void Function({
    required DateTime fromDate,
    required DateTime vDate,
    required int days,
    required int proRent,
    required int extra,
    required bool autoAdjustDep,
  }) onScheduleAutoVacate;
  final void Function({
    required DateTime fromDate,
    required DateTime vDate,
    required int days,
    required int proRent,
    required int extra,
    required bool autoAdjustDep,
    required bool markBalancePaid,
    required String collectedBy,
  }) onSettleNow;

  const VacateSettlementDialog({
    super.key,
    required this.room,
    required this.tenant,
    required this.partnerName,
    required this.initialVacateDate,
    required this.getLastDueDate,
    required this.computeCalc,
    required this.onScheduleAutoVacate,
    required this.onSettleNow,
  });

  @override
  State<VacateSettlementDialog> createState() => _VacateSettlementDialogState();
}

class _VacateSettlementDialogState extends State<VacateSettlementDialog> {
  late DateTime _vDate;
  late DateTime _fromDate;
  late final TextEditingController _daysC;
  late final TextEditingController _rentC;
  final _extraC = TextEditingController(text: '0');
  late bool _autoAdjustDep;
  bool _markBalancePaid = true;
  String _collectedBy = 'me';

  String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _fmt(String iso) {
    final p = iso.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
  }

  int _daysBetween(DateTime a, DateTime b) {
    final d = DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;
    return d < 0 ? 0 : d;
  }

  @override
  void initState() {
    super.initState();
    _vDate = widget.initialVacateDate;
    final initCalc = widget.computeCalc(widget.tenant, _vDate);
    _fromDate = initCalc['fromDate'] as DateTime;
    _daysC = TextEditingController(text: '${initCalc['days']}');
    _rentC = TextEditingController(text: '${initCalc['proRent']}');
    _autoAdjustDep = widget.tenant.depositPaid > 0
        ? widget.tenant.autoSettleDeposit
        : false;
  }

  @override
  void dispose() {
    _daysC.dispose();
    _rentC.dispose();
    _extraC.dispose();
    super.dispose();
  }

  Widget _whoChip(String val, String label) {
    final sel = _collectedBy == val;
    final c = val == 'partner' ? _purple : _blue;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _collectedBy = val),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          decoration: BoxDecoration(
            color: sel ? c.withOpacity(0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: sel ? c : Colors.grey.shade400),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                sel ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 15,
                color: sel ? c : Colors.grey.shade600,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: sel ? FontWeight.bold : FontWeight.w500,
                    color: sel ? c : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tenant;
    final perDay = t.monthlyRent / 30.0;
    final calc =
        widget.computeCalc(t, _vDate, customFrom: _fromDate);
    final fromIso = _iso(_fromDate);
    final vIso = _iso(_vDate);
    final isFuture = vIso.compareTo(_iso(DateTime.now())) > 0;
    final prevDue = calc['prevDue'] as int;
    final paidNow = calc['paidNow'] as int;
    final proRent =
        (int.tryParse(_rentC.text.trim()) ?? 0).clamp(0, 9999999);
    final extra =
        (int.tryParse(_extraC.text.trim()) ?? 0).clamp(0, 9999999);
    final totalCharges = prevDue + proRent + extra;
    final remBeforeDep = totalCharges - paidNow;
    final depUsed = _autoAdjustDep ? t.depositPaid : 0;
    final netSettle = depUsed - remBeforeDep;

    Widget row(String l, String v, {Color? c, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  l,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                v,
                style: TextStyle(
                  fontSize: 12,
                  color: c,
                  fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                ),
              ),
            ],
          ),
        );

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.exit_to_app, color: _red),
          SizedBox(width: 8),
          Expanded(
            child: Text('Vacate & Settlement', style: TextStyle(fontSize: 17)),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final p = await showDatePicker(
                          context: context,
                          initialDate: _fromDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (p != null) {
                          final cleanP = DateTime(p.year, p.month, p.day);
                          final d = _daysBetween(cleanP, _vDate);
                          setState(() {
                            _fromDate = cleanP;
                            _daysC.text = '$d';
                            _rentC.text = '${(perDay * d).round()}';
                          });
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'From (Last Due)',
                          border: OutlineInputBorder(),
                          isDense: true,
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        ),
                        child: Text(
                          _fmt(fromIso),
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 12.5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final p = await showDatePicker(
                          context: context,
                          initialDate: _vDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (p != null) {
                          final cleanV = DateTime(p.year, p.month, p.day);
                          final newFrom = widget.getLastDueDate(t, cleanV);
                          final d = _daysBetween(newFrom, cleanV);
                          setState(() {
                            _vDate = cleanV;
                            _fromDate = newFrom;
                            _daysC.text = '$d';
                            _rentC.text = '${(perDay * d).round()}';
                          });
                        }
                      },
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: isFuture ? 'Vacate (Auto)' : 'Vacate Date',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 10),
                        ),
                        child: Text(
                          _fmt(vIso),
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 12.5),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Due Day: ${t.dueDay} • ₹${perDay.toStringAsFixed(1)}/day${isFuture ? ' • Future date → Auto-Vacate' : ''}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _daysC,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Days (/30)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final d = double.tryParse(v.trim());
                        if (d != null && d >= 0) {
                          setState(
                              () => _rentC.text = '${(perDay * d).round()}');
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _rentC,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Pro-Rata Rent (Editable)',
                        prefixText: '₹ ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _extraC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Extra Charges / Deductions (Elec, Damage)',
                  prefixText: '₹ ',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (t.depositPaid > 0)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _autoAdjustDep,
                  onChanged: (v) => setState(() => _autoAdjustDep = v == true),
                  title: Text(
                    'Adjust Security Deposit (₹${t.depositPaid})',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              if (!isFuture && netSettle < 0) ...[
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _markBalancePaid,
                  onChanged: (v) =>
                      setState(() => _markBalancePaid = v == true),
                  title: Text(
                    'Mark remaining ₹${-netSettle} as paid now',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                if (_markBalancePaid) ...[
                  Row(
                    children: [
                      _whoChip('me', 'Me'),
                      const SizedBox(width: 8),
                      _whoChip('partner', widget.partnerName),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ],
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (netSettle >= 0 ? _green : _red).withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: (netSettle >= 0 ? _green : _red).withOpacity(0.35),
                  ),
                ),
                child: Column(
                  children: [
                    if (prevDue > 0)
                      row('Prev Month Balance', '₹$prevDue', c: _red),
                    row('Rent (${_daysC.text.trim()}d from ${_fmt(fromIso)})',
                        '₹$proRent'),
                    if (extra > 0) row('Extra Charges', '₹$extra'),
                    if (paidNow > 0)
                      row('Already Paid', '-₹$paidNow', c: _green),
                    if (_autoAdjustDep && t.depositPaid > 0)
                      row('Security Deposit Held', '-₹${t.depositPaid}',
                          c: Colors.teal),
                    const Divider(height: 12),
                    row(
                      netSettle > 0
                          ? 'Refund to Tenant'
                          : (netSettle < 0
                              ? 'Collect from Tenant'
                              : 'Final Settlement'),
                      netSettle > 0
                          ? '₹$netSettle'
                          : (netSettle < 0
                              ? '₹${-netSettle}'
                              : 'Settled (₹0)'),
                      c: netSettle >= 0 ? _green : _red,
                      bold: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_long_outlined, size: 17),
                  label: const Text('Share Settlement Receipt'),
                  onPressed: () {
                    final b = StringBuffer()
                      ..writeln('=== FINAL SETTLEMENT RECEIPT ===')
                      ..writeln(
                          'Tenant: ${t.name} (${widget.room.name} - Bed ${t.bedIndex + 1})')
                      ..writeln('From (Last Due): ${_fmt(fromIso)}')
                      ..writeln(
                          'Vacate Date: ${_fmt(vIso)} (${_daysC.text.trim()} days)');
                    if (prevDue > 0) b.writeln('Prev Month Balance: ₹$prevDue');
                    b.writeln('Rent (${_daysC.text.trim()}/30d): ₹$proRent');
                    if (extra > 0) b.writeln('Extra Charges: ₹$extra');
                    b.writeln('Total Charges: ₹$totalCharges');
                    if (paidNow > 0) b.writeln('Already Paid: -₹$paidNow');
                    if (depUsed > 0) {
                      b.writeln('Security Deposit Held: -₹$depUsed');
                    }
                    b.writeln('--------------------------------');
                    if (netSettle > 0) {
                      b.writeln('REFUND TO TENANT: ₹$netSettle');
                    } else if (netSettle < 0) {
                      b.writeln('COLLECT FROM TENANT: ₹${-netSettle}');
                    } else {
                      b.writeln('STATUS: FULLY SETTLED (₹0)');
                    }
                    Share.share(b.toString());
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (isFuture)
          FilledButton.tonal(
            onPressed: () {
              final d = int.tryParse(_daysC.text.trim()) ?? 0;
              Navigator.pop(context);
              widget.onScheduleAutoVacate(
                fromDate: _fromDate,
                vDate: _vDate,
                days: d,
                proRent: proRent,
                extra: extra,
                autoAdjustDep: _autoAdjustDep,
              );
            },
            child: const Text('Schedule Auto-Vacate'),
          ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _red),
          onPressed: () {
            final d = int.tryParse(_daysC.text.trim()) ?? 0;
            Navigator.pop(context);
            widget.onSettleNow(
              fromDate: _fromDate,
              vDate: _vDate,
              days: d,
              proRent: proRent,
              extra: extra,
              autoAdjustDep: _autoAdjustDep,
              markBalancePaid: _markBalancePaid,
              collectedBy: _collectedBy,
            );
          },
          child: const Text('Settle & Vacate Now'),
        ),
      ],
    );
  }
}
