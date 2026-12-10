import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/room.dart';
import '../models/tenant.dart';
import '../models/log_entry.dart';

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFD97706);
const _purple = Color(0xFF7C3AED);

class BedSheetDialog extends StatefulWidget {
  final RoomModel room;
  final Tenant tenant;
  final String monthName;
  final String partnerName;
  final int paid;
  final int rent;
  final int prevRaw;
  final int prevRem;
  final int curRem;
  final int totalDue;
  final bool isOverdue;
  final List<LogEntry> recentLogs;
  final VoidCallback onEditTenant;
  final VoidCallback onOpenVacate;
  final VoidCallback onOpenProRata;
  final VoidCallback onCancelAutoVacate;
  final void Function(int amount, String collectedBy) onAddRent;
  final void Function(String collectedBy) onFullRent;
  final void Function(int amount, String collectedBy) onAddDeposit;
  final Future<void> Function() onResetRent;

  const BedSheetDialog({
    super.key,
    required this.room,
    required this.tenant,
    required this.monthName,
    required this.partnerName,
    required this.paid,
    required this.rent,
    required this.prevRaw,
    required this.prevRem,
    required this.curRem,
    required this.totalDue,
    required this.isOverdue,
    required this.recentLogs,
    required this.onEditTenant,
    required this.onOpenVacate,
    required this.onOpenProRata,
    required this.onCancelAutoVacate,
    required this.onAddRent,
    required this.onFullRent,
    required this.onAddDeposit,
    required this.onResetRent,
  });

  @override
  State<BedSheetDialog> createState() => _BedSheetDialogState();
}

class _BedSheetDialogState extends State<BedSheetDialog> {
  final _rentC = TextEditingController();
  final _depC = TextEditingController();
  String _collectedBy = 'me';

  @override
  void dispose() {
    _rentC.dispose();
    _depC.dispose();
    super.dispose();
  }

  String _fmt(String iso) {
    final p = iso.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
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
    final depBal = (t.depositAmount - t.depositPaid).clamp(0, t.depositAmount);

    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              '${t.name} (${widget.room.name})',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () {
              Navigator.pop(context);
              widget.onEditTenant();
            },
          ),
          IconButton(
            tooltip: 'Vacate & Settlement',
            icon: const Icon(Icons.person_remove_outlined,
                color: Colors.red, size: 20),
            onPressed: () {
              Navigator.pop(context);
              widget.onOpenVacate();
            },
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
              if (t.autoVacate && t.vacateDate.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: _amber.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _amber.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.event_available,
                          size: 16, color: _amber),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Auto-Vacate: ${_fmt(t.vacateDate)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _amber,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          Navigator.pop(context);
                          widget.onCancelAutoVacate();
                        },
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 12,
                            color: _red,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.prevRaw > 0) ...[
                      Text(
                        'Prev Balance (Carry Forward): ₹${widget.prevRaw}${widget.prevRem != widget.prevRaw ? ' • Rem: ₹${widget.prevRem}' : ''}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: widget.prevRem > 0 ? _red : _green,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                        'Current Rent (${widget.monthName}): ₹${widget.rent} • Due Day: ${t.dueDay}'),
                    Text(
                      'Paid (${widget.monthName}): ₹${widget.paid} • Current Bal: ₹${widget.curRem}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: widget.curRem == 0
                            ? _green
                            : (widget.isOverdue ? _red : _blue),
                      ),
                    ),
                    if (widget.prevRaw > 0)
                      Text(
                        'Total Due Now: ₹${widget.totalDue}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: widget.totalDue == 0 ? _green : _red,
                        ),
                      ),
                    const Divider(),
                    Text(
                      'Deposit Held: ₹${t.depositPaid} / ₹${t.depositAmount} ${depBal > 0 ? "(Due: ₹$depBal)" : "✓"}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, color: Colors.teal),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.calculate_outlined, size: 16),
                      label: const Text('30-Day Calc',
                          style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onOpenProRata();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.exit_to_app,
                          size: 16, color: _red),
                      label: const Text('Vacate & Settle',
                          style: TextStyle(fontSize: 12, color: _red)),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onOpenVacate();
                      },
                    ),
                  ),
                ],
              ),
              if (t.phone.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.call, size: 18),
                        label: const Text('Call'),
                        onPressed: () =>
                            launchUrl(Uri.parse('tel:${t.phone}')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.chat, size: 18),
                        label: const Text('WhatsApp'),
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF25D366)),
                        onPressed: () {
                          final phone =
                              t.phone.replaceAll(RegExp(r'[^0-9]'), '');
                          final body = widget.prevRem > 0
                              ? 'Hello ${t.name}, your rent details for ${widget.monthName}:\nPrev Balance: ₹${widget.prevRem}\nCurrent Rent: ₹${widget.curRem}\nTotal Due: ₹${widget.totalDue}\nPlease pay at the earliest. Thank you.'
                              : 'Hello ${t.name}, regarding your rent for ${widget.monthName} (Balance: ₹${widget.curRem}).';
                          final msg = Uri.encodeComponent(body);
                          launchUrl(
                            Uri.parse('https://wa.me/91$phone?text=$msg'),
                            mode: LaunchMode.externalApplication,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              const Text(
                'Collected By:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  _whoChip('me', 'Me'),
                  const SizedBox(width: 8),
                  _whoChip('partner', widget.partnerName),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: _rentC,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Add Rent (₹)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () {
                      final add = int.tryParse(_rentC.text.trim()) ?? 0;
                      Navigator.pop(context);
                      if (add > 0) widget.onAddRent(add, _collectedBy);
                    },
                    child: const Text('Add'),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onFullRent(_collectedBy);
                    },
                    child: const Text('Full'),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: _depC,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Add Deposit (₹)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.tonal(
                    onPressed: () {
                      final add = int.tryParse(_depC.text.trim()) ?? 0;
                      Navigator.pop(context);
                      if (add > 0) widget.onAddDeposit(add, _collectedBy);
                    },
                    child: const Text('Add Dep'),
                  ),
                ],
              ),
              if (widget.recentLogs.isNotEmpty) ...[
                const Divider(height: 22),
                const Text(
                  'Recent Activity / Payment History:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(height: 6),
                for (final l in widget.recentLogs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          l.type == 'rent'
                              ? Icons.check_circle_outline
                              : Icons.history,
                          size: 14,
                          color: _green,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${l.title} • ${l.time}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (widget.paid > 0)
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await widget.onResetRent();
            },
            child:
                const Text('Reset Rent', style: TextStyle(color: Colors.red)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
