import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _red = Color(0xFFDC2626);
const _purple = Color(0xFF7C3AED);

class PartnerDialog extends StatefulWidget {
  final String partnerName;
  final String monthName;
  final int monthRent;
  final int monthDeposit;
  final int monthExpense;
  final int monthHandover;
  final int overallNet;
  final List> recentTxns;
  final void Function(String newName) onSaveName;
  final void Function(int amount, String note) onRecordHandover;
  final void Function(String msg) onMessage;

  const PartnerDialog({
    super.key,
    required this.partnerName,
    required this.monthName,
    required this.monthRent,
    required this.monthDeposit,
    required this.monthExpense,
    required this.monthHandover,
    required this.overallNet,
    required this.recentTxns,
    required this.onSaveName,
    required this.onRecordHandover,
    required this.onMessage,
  });

  @override
  State<PartnerDialog> createState() => _PartnerDialogState();
}

class _PartnerDialogState extends State<PartnerDialog> {
  late final TextEditingController _nameC;
  final _handC = TextEditingController();
  final _noteC = TextEditingController();
  late String _label;
  late int _mHand;
  late int _allNet;

  @override
  void initState() {
    super.initState();
    _label = widget.partnerName;
    _mHand = widget.monthHandover;
    _allNet = widget.overallNet;
    _nameC = TextEditingController(text: _label);
  }

  @override
  void dispose() {
    _nameC.dispose();
    _handC.dispose();
    _noteC.dispose();
    super.dispose();
  }

  Widget _statRow(String l, int v, {Color? c, bool bold = false}) => Padding(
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
              v < 0 ? '-₹${-v}' : '₹$v',
              style: TextStyle(
                fontSize: 12,
                color: c,
                fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final mNet =
        widget.monthRent + widget.monthDeposit - widget.monthExpense - _mHand;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.handshake_outlined, color: _purple),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Partner: $_label',
                style: const TextStyle(fontSize: 17)),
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
                    child: TextField(
                      controller: _nameC,
                      decoration: const InputDecoration(
                        labelText: 'Partner Name',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.tonal(
                    onPressed: () {
                      final nm = _nameC.text.trim();
                      final clean = nm.isEmpty ? 'Partner' : nm;
                      setState(() => _label = clean);
                      widget.onSaveName(clean);
                      widget.onMessage('Partner name saved: $clean');
                    },
                    child: const Text('Save'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _purple.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _purple.withOpacity(0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.monthName} Summary ($_label)',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    _statRow('Rent Collected', widget.monthRent, c: _green),
                    _statRow('Deposit Collected', widget.monthDeposit,
                        c: Colors.teal),
                    _statRow('Expenses Paid', widget.monthExpense, c: _red),
                    if (_mHand > 0)
                      _statRow('Handed Over to Me', _mHand, c: _blue),
                    const Divider(height: 12),
                    _statRow('${widget.monthName} Balance with $_label', mNet,
                        c: mNet >= 0 ? _purple : _red, bold: true),
                    _statRow('Overall Balance with $_label', _allNet,
                        c: _allNet >= 0 ? _purple : _red, bold: true),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Record Handover (Partner → Me):',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _handC,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Amount (₹)',
                        prefixText: '₹ ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _noteC,
                      decoration: const InputDecoration(
                        labelText: 'Note (Cash/UPI)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _purple),
                  icon: const Icon(Icons.check_circle_outline, size: 17),
                  label: const Text('Record Handover'),
                  onPressed: () {
                    final amt = int.tryParse(_handC.text.trim()) ?? 0;
                    if (amt <= 0) {
                      widget.onMessage('Enter handover amount');
                      return;
                    }
                    final nt = _noteC.text.trim();
                    widget.onRecordHandover(amt, nt);
                    setState(() {
                      _mHand += amt;
                      _allNet -= amt;
                    });
                    _handC.clear();
                    _noteC.clear();
                    widget.onMessage('Recorded ₹$amt received from $_label.');
                  },
                ),
              ),
              if (widget.recentTxns.isNotEmpty) ...[
                const Divider(height: 18),
                Text(
                  'Recent $_label Transactions:',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
                const SizedBox(height: 4),
                for (final x in widget.recentTxns)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• ${x['kind'] == 'handover' ? 'Handover' : (x['kind'] == 'deposit' ? 'Deposit' : 'Rent')}: ₹${x['amount']}${(x['note'] ?? '').toString().isNotEmpty ? ' (${x['note']})' : ''} • ${x['time']}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Share.share(
              'EasyRent Partner Summary ($_label - ${widget.monthName})\nRent Collected: ₹${widget.monthRent}\nDeposit Collected: ₹${widget.monthDeposit}\nExpenses Paid: ₹${widget.monthExpense}\nHanded Over: ₹$_mHand\n${widget.monthName} Net Balance: ₹$mNet\nOverall Balance: ₹$_allNet',
            );
          },
          child: const Text('Share'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
