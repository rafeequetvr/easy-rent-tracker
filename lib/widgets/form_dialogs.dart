import 'package:flutter/material.dart';
import '../models/room.dart';
import '../models/tenant.dart';
import '../models/expense.dart';

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _red = Color(0xFFDC2626);
const _purple = Color(0xFF7C3AED);

Widget _tf(TextEditingController c, String label,
        {bool digits = false, String? prefix}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: c,
        keyboardType: digits ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(
          labelText: label,
          prefixText: prefix,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );

Widget _whoSelector(
    String current, String partnerName, void Function(String v) onChanged) {
  Widget chip(String val, String label) {
    final sel = current == val;
    final c = val == 'partner' ? _purple : _blue;
    return Expanded(
      child: InkWell(
        onTap: () => onChanged(val),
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

  return Row(children: [
    chip('me', 'Me'),
    const SizedBox(width: 8),
    chip('partner', partnerName),
  ]);
}

void openLockSettingsDialog({
  required BuildContext context,
  required String currentPin,
  required bool lockEnabled,
  required void Function(bool on, String pin) onSave,
  required VoidCallback onLockNow,
  required void Function(String msg) onMessage,
}) {
  final pinC = TextEditingController(text: currentPin);
  var on = lockEnabled;
  showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setSt) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.fingerprint, color: _blue),
          SizedBox(width: 8),
          Text('App Lock Settings'),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: on,
            onChanged: (v) => setSt(() => on = v),
            title: const Text('Enable Fingerprint & PIN Lock',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: pinC,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(
              labelText: 'Backup PIN (4-6 digits)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ]),
        actions: [
          if (lockEnabled)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                onLockNow();
              },
              child: const Text('Lock Now'),
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (pinC.text.trim().length < 4) {
                onMessage('PIN must be at least 4 digits!');
                return;
              }
              onSave(on, pinC.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

void openExpenseFormDialog({
  required BuildContext context,
  ExpenseItem? exp,
  required DateTime defaultDate,
  required String partnerName,
  required void Function(String title, String cat, int amt, DateTime date,
      String paidBy) onSave,
  required VoidCallback? onDelete,
  required void Function(String msg) onMessage,
}) {
  const cats = [
    'Rent', 'Electricity', 'Water', 'Maintenance',
    'Wifi', 'Cleaning', 'Salary', 'Other'
  ];
  final titleC = TextEditingController(text: exp?.title ?? '');
  final amtC =
      TextEditingController(text: exp == null ? '' : '${exp.amount}');
  var date = exp != null
      ? (DateTime.tryParse(exp.date) ?? defaultDate)
      : defaultDate;
  var cat = exp == null
      ? 'Electricity'
      : (cats.contains(exp.category) ? exp.category : 'Other');
  var paidBy = exp?.paidBy ?? 'me';

  showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setSt) => AlertDialog(
        title: Text(exp == null ? 'Add Expense' : 'Edit Expense'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Paid By:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              _whoSelector(paidBy, partnerName, (v) => setSt(() => paidBy = v)),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: cat,
                decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final c in cats)
                    DropdownMenuItem(value: c, child: Text(c))
                ],
                onChanged: (v) => setSt(() => cat = v ?? 'Other'),
              ),
              const SizedBox(height: 10),
              _tf(titleC, 'Description / Note'),
              _tf(amtC, 'Amount (₹)', digits: true, prefix: '₹ '),
              InkWell(
                onTap: () async {
                  final p = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035));
                  if (p != null) setSt(() => date = p);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    border: OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                  ),
                  child: Text(
                      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (exp != null && onDelete != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                onDelete();
              },
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final amt = int.tryParse(amtC.text.trim()) ?? 0;
              if (amt <= 0) {
                onMessage('Enter a valid amount');
                return;
              }
              final title =
                  titleC.text.trim().isEmpty ? cat : titleC.text.trim();
              onSave(title, cat, amt, date, paidBy);
              Navigator.pop(ctx);
            },
            child: Text(exp == null ? 'Save' : 'Update'),
          ),
        ],
      ),
    ),
  );
}

void openRoomFormDialog({
  required BuildContext context,
  RoomModel? room,
  required String defaultFloor,
  required bool Function(int newBeds) canReduceBeds,
  required void Function(String name, String floor, int beds, int rent) onSave,
  required VoidCallback? onDelete,
  required void Function(String msg) onMessage,
}) {
  final nameC = TextEditingController(text: room?.name ?? '');
  final floorC = TextEditingController(text: room?.floor ?? defaultFloor);
  final bedsC = TextEditingController(text: '${room?.totalBeds ?? 4}');
  final rentC = TextEditingController(text: '${room?.defaultRent ?? 4000}');

  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(room == null ? 'Add Room' : 'Edit Room'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _tf(nameC, 'Room Name (e.g. Room F1)'),
          _tf(floorC, 'Floor (e.g. First Floor)'),
          _tf(bedsC, 'Total Beds', digits: true),
          _tf(rentC, 'Rent Per Bed (₹)', digits: true),
        ]),
      ),
      actions: [
        if (room != null && onDelete != null)
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              onDelete();
            },
            child:
                const Text('Delete Room', style: TextStyle(color: Colors.red)),
          ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final name = nameC.text.trim();
            final beds = (int.tryParse(bedsC.text) ?? 4).clamp(1, 20);
            if (name.isEmpty) {
              onMessage('Enter room name');
              return;
            }
            if (!canReduceBeds(beds)) {
              onMessage('Vacate tenants in beds above $beds first');
              return;
            }
            final floor = floorC.text.trim().isEmpty
                ? 'Ground Floor'
                : floorC.text.trim();
            final rent = int.tryParse(rentC.text) ?? 4000;
            onSave(name, floor, beds, rent);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

void openTenantFormDialog({
  required BuildContext context,
  required RoomModel room,
  required int bed,
  Tenant? tenant,
  required String partnerName,
  required void Function(String name, String phone, int rent, int dueDay,
      int depTotal, int depPaid, String depCollectedBy) onSave,
  required void Function(String msg) onMessage,
}) {
  final nameC = TextEditingController(text: tenant?.name ?? '');
  final phoneC = TextEditingController(text: tenant?.phone ?? '');
  final rentC =
      TextEditingController(text: '${tenant?.monthlyRent ?? room.defaultRent}');
  final dueC = TextEditingController(text: '${tenant?.dueDay ?? 5}');
  final depTC = TextEditingController(text: '${tenant?.depositAmount ?? 2000}');
  final depPC = TextEditingController(text: '${tenant?.depositPaid ?? 2000}');
  var depCollectedBy = 'me';

  showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setSt) => AlertDialog(
        title: Text(tenant == null
            ? 'Assign Bed ${bed + 1} (${room.name})'
            : 'Edit Tenant'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _tf(nameC, 'Tenant Name'),
              _tf(phoneC, 'Phone Number', digits: true),
              _tf(rentC, 'Monthly Rent (₹)', digits: true),
              _tf(dueC, 'Rent Due Day (1-31)', digits: true),
              _tf(depTC, 'Total Deposit Agreed (₹)', digits: true),
              _tf(depPC, 'Deposit Paid (₹)', digits: true),
              if (tenant == null) ...[
                const Text('Deposit Collected By:',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                _whoSelector(depCollectedBy, partnerName,
                    (v) => setSt(() => depCollectedBy = v)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (nameC.text.trim().isEmpty) {
                onMessage('Enter tenant name');
                return;
              }
              onSave(
                nameC.text.trim(),
                phoneC.text.trim(),
                int.tryParse(rentC.text) ?? room.defaultRent,
                (int.tryParse(dueC.text) ?? 5).clamp(1, 31),
                int.tryParse(depTC.text) ?? 0,
                int.tryParse(depPC.text) ?? 0,
                depCollectedBy,
              );
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

void openProRataDialog({
  required BuildContext context,
  required RoomModel room,
  required Tenant tenant,
  required String lastDueFormatted,
  required int initialDays,
  required void Function(int rent, String daysTxt, bool adjustDeposit) onApply,
}) {
  final daysC = TextEditingController(text: '$initialDays');
  final perDay = tenant.monthlyRent / 30.0;
  var calcAmt = (perDay * initialDays).round();
  final amtC = TextEditingController(text: '$calcAmt');

  showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setSt) {
        final refund = tenant.depositPaid - calcAmt;
        return AlertDialog(
          title: const Row(children: [
            Icon(Icons.calculate_outlined, color: _blue),
            SizedBox(width: 8),
            Expanded(
              child: Text('30-Day Rent Calculator',
                  style: TextStyle(fontSize: 16)),
            ),
          ]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Monthly Rent: ₹${tenant.monthlyRent}/month (₹${perDay.toStringAsFixed(1)}/day)\nLast Due: $lastDueFormatted → Today: $initialDays days\nDeposit Held: ₹${tenant.depositPaid}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: daysC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Days Stayed from Due Date (/30)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final d = double.tryParse(v.trim());
                    if (d != null && d >= 0) {
                      final computed = (perDay * d).round();
                      setSt(() {
                        calcAmt = computed;
                        amtC.text = '$computed';
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amtC,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Calculated Rent (Editable)',
                    prefixText: '₹ ',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) =>
                      setSt(() => calcAmt = int.tryParse(v.trim()) ?? 0),
                ),
                if (tenant.depositPaid > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.teal.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      refund >= 0
                          ? 'Deposit ₹${tenant.depositPaid} - Rent ₹$calcAmt = Refund ₹$refund'
                          : 'Deposit ₹${tenant.depositPaid} - Rent ₹$calcAmt = Balance Due ₹${-refund}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: refund >= 0 ? _green : _red,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            if (tenant.depositPaid > 0)
              OutlinedButton(
                onPressed: () {
                  final r = int.tryParse(amtC.text.trim()) ?? 0;
                  Navigator.pop(ctx);
                  onApply(r, daysC.text.trim(), true);
                },
                child: const Text('Adjust Deposit'),
              ),
            FilledButton(
              onPressed: () {
                final r = int.tryParse(amtC.text.trim()) ?? 0;
                Navigator.pop(ctx);
                onApply(r, daysC.text.trim(), false);
              },
              child: const Text('Set Rent'),
            ),
          ],
        );
      },
    ),
  );
}
