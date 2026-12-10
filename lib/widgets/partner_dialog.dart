import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

class PartnerDialog extends StatefulWidget {
  final String partnerName, monthName;
  final int monthRent, monthDeposit, monthExpense, monthHandover, overallNet;
  final List recentTxns;
  final void Function(String) onSaveName;
  final void Function(int, String) onRecordHandover;
  final void Function(String) onMessage;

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
  late final _nameC = TextEditingController(text: widget.partnerName);
  final _handC = TextEditingController(), _noteC = TextEditingController();
  late String _label = widget.partnerName;
  late int _mHand = widget.monthHandover, _allNet = widget.overallNet;

  @override
  void dispose() {
    _nameC.dispose();
    _handC.dispose();
    _noteC.dispose();
    super.dispose();
  }

  Widget _row(String l, int v, {Color? c, bool b = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text(l, style: TextStyle(fontSize: 12, fontWeight: b ? FontWeight.bold : null))),
          Text(v < 0 ? '-₹${-v}' : '₹$v', style: TextStyle(fontSize: 12, color: c, fontWeight: b ? FontWeight.bold : FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    const purple = Color(0xFF7C3AED);
    final mNet = widget.monthRent + widget.monthDeposit - widget.monthExpense - _mHand;
    return AlertDialog(
      title: Row(children: [const Icon(Icons.handshake_outlined, color: purple), const SizedBox(width: 8), Expanded(child: Text('Partner: $_label', style: const TextStyle(fontSize: 17)))]),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: TextField(controller: _nameC, decoration: const InputDecoration(labelText: 'Partner Name', isDense: true, border: OutlineInputBorder()))),
              const SizedBox(width: 6),
              FilledButton.tonal(
                onPressed: () {
                  final nm = _nameC.text.trim().isEmpty ? 'Partner' : _nameC.text.trim();
                  setState(() => _label = nm);
                  widget.onSaveName(nm);
                  widget.onMessage('Saved: $nm');
                },
                child: const Text('Save'),
              ),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: purple.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
              child: Column(children: [
                _row('Rent Collected', widget.monthRent, c: const Color(0xFF15803D)),
                _row('Deposit Collected', widget.monthDeposit, c: Colors.teal),
                _row('Expenses Paid', widget.monthExpense, c: const Color(0xFFDC2626)),
                if (_mHand > 0) _row('Handed Over', _mHand, c: const Color(0xFF2563EB)),
                const Divider(height: 10),
                _row('${widget.monthName} Balance', mNet, c: mNet >= 0 ? purple : Colors.red, b: true),
                _row('Overall Balance', _allNet, c: _allNet >= 0 ? purple : Colors.red, b: true),
              ]),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: _handC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Handover ₹', isDense: true, border: OutlineInputBorder()))),
              const SizedBox(width: 6),
              Expanded(child: TextField(controller: _noteC, decoration: const InputDecoration(labelText: 'Note', isDense: true, border: OutlineInputBorder()))),
            ]),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: purple),
                onPressed: () {
                  final amt = int.tryParse(_handC.text.trim()) ?? 0;
                  if (amt <= 0) return;
                  widget.onRecordHandover(amt, _noteC.text.trim());
                  setState(() {
                    _mHand += amt;
                    _allNet -= amt;
                  });
                  _handC.clear();
                  _noteC.clear();
                },
                child: const Text('Record Handover'),
              ),
            ),
            for (final x in widget.recentTxns)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• ${x['kind']}: ₹${x['amount']} (${x['time']})', style: const TextStyle(fontSize: 11)),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Share.share('Partner ($_label - ${widget.monthName})\nCollected: ₹${widget.monthRent + widget.monthDeposit}\nExpenses: ₹${widget.monthExpense}\nNet Balance: ₹$mNet'), child: const Text('Share')),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }
}
