import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const EasyRentApp());
}

class EasyRentApp extends StatelessWidget {
  const EasyRentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EasyRent Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF4F6FB),
      ),
      home: const RentTrackerHome(),
    );
  }
}

class Tenant {
  final String id;
  final String name;
  final String room;
  final String phone;
  final int monthlyRent;
  final int dueDay;
  final int securityDeposit;
  final int depositPaid;
  final String startMonth; // Format: "YYYY-MM"
  final bool isVacated;
  final String? vacatedMonth; // Format: "YYYY-MM"
  final String? vacateSummary;

  Tenant({
    required this.id,
    required this.name,
    required this.room,
    required this.phone,
    required this.monthlyRent,
    required this.dueDay,
    required this.securityDeposit,
    required this.depositPaid,
    required this.startMonth,
    this.isVacated = false,
    this.vacatedMonth,
    this.vacateSummary,
  });

  Tenant copyWith({
    String? name,
    String? room,
    String? phone,
    int? monthlyRent,
    int? dueDay,
    int? securityDeposit,
    int? depositPaid,
    String? startMonth,
    bool? isVacated,
    String? vacatedMonth,
    String? vacateSummary,
  }) {
    return Tenant(
      id: id,
      name: name ?? this.name,
      room: room ?? this.room,
      phone: phone ?? this.phone,
      monthlyRent: monthlyRent ?? this.monthlyRent,
      dueDay: dueDay ?? this.dueDay,
      securityDeposit: securityDeposit ?? this.securityDeposit,
      depositPaid: depositPaid ?? this.depositPaid,
      startMonth: startMonth ?? this.startMonth,
      isVacated: isVacated ?? this.isVacated,
      vacatedMonth: vacatedMonth ?? this.vacatedMonth,
      vacateSummary: vacateSummary ?? this.vacateSummary,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'room': room,
        'phone': phone,
        'monthlyRent': monthlyRent,
        'dueDay': dueDay,
        'securityDeposit': securityDeposit,
        'depositPaid': depositPaid,
        'startMonth': startMonth,
        'isVacated': isVacated,
        'vacatedMonth': vacatedMonth,
        'vacateSummary': vacateSummary,
      };

  factory Tenant.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final defaultMonth =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    return Tenant(
      id: json['id'].toString(),
      name: json['name'] ?? '',
      room: json['room'] ?? '',
      phone: json['phone'] ?? '',
      monthlyRent: (json['monthlyRent'] as num?)?.toInt() ?? 4000,
      dueDay: (json['dueDay'] as num?)?.toInt() ?? 5,
      securityDeposit: (json['securityDeposit'] as num?)?.toInt() ?? 2000,
      depositPaid: (json['depositPaid'] as num?)?.toInt() ?? 0,
      startMonth: json['startMonth'] ?? defaultMonth,
      isVacated: json['isVacated'] ?? false,
      vacatedMonth: json['vacatedMonth'],
      vacateSummary: json['vacateSummary'],
    );
  }
}

class PaymentRecord {
  final int paidAmount;
  final int? customRent; // Used when prorated on vacate month
  final String lastUpdated;

  PaymentRecord({
    required this.paidAmount,
    this.customRent,
    required this.lastUpdated,
  });

  Map<String, dynamic> toJson() => {
        'paidAmount': paidAmount,
        'customRent': customRent,
        'lastUpdated': lastUpdated,
      };

  factory PaymentRecord.fromJson(Map<String, dynamic> json) => PaymentRecord(
        paidAmount: (json['paidAmount'] as num?)?.toInt() ?? 0,
        customRent: (json['customRent'] as num?)?.toInt(),
        lastUpdated: json['lastUpdated'] ?? '',
      );
}

class RentTrackerHome extends StatefulWidget {
  const RentTrackerHome({super.key});

  @override
  State<RentTrackerHome> createState() => _RentTrackerHomeState();
}

class _RentTrackerHomeState extends State<RentTrackerHome> {
  static const String _storageKey = 'easyrent_flutter_v3';

  List<Tenant> _tenants = [];
  Map<String, Map<String, PaymentRecord>> _payments = {};

  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String _filter = 'all'; // 'all', 'due', 'partial', 'paid', 'deposit_due', 'vacated'
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  String _formatMonthKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

  DateTime _parseMonthKey(String key) {
    final parts = key.split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]) ?? DateTime.now().year;
      final m = int.tryParse(parts[1]) ?? DateTime.now().month;
      return DateTime(y, m);
    }
    return DateTime(DateTime.now().year, DateTime.now().month);
  }

  String get _monthKey => _formatMonthKey(_selectedMonth);

  String get _monthDisplay {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[_selectedMonth.month - 1]} ${_selectedMonth.year}';
  }

  // Check if tenant is active in the currently selected month
  bool _isTenantVisibleInMonth(Tenant t, String targetMonthKey) {
    if (targetMonthKey.compareTo(t.startMonth) < 0) return false;
    if (t.isVacated &&
        t.vacatedMonth != null &&
        targetMonthKey.compareTo(t.vacatedMonth!) > 0) {
      return false;
    }
    return true;
  }

  // Rent charged for a specific single month (supports prorated customRent)
  int _getRentForSingleMonth(Tenant t, String mKey) {
    return _payments[mKey]?[t.id]?.customRent ?? t.monthlyRent;
  }

  // Rent paid in a specific single month
  int _getPaidForSingleMonth(String tenantId, String mKey) {
    return _payments[mKey]?[tenantId]?.paidAmount ?? 0;
  }

  // Carry-forward unpaid arrears from all months BEFORE targetMonth
  int _getPreviousArrears(Tenant t, DateTime targetMonth) {
    final start = _parseMonthKey(t.startMonth);
    if (!start.isBefore(targetMonth)) return 0;

    int arrears = 0;
    DateTime cursor = DateTime(start.year, start.month);
    while (cursor.isBefore(targetMonth)) {
      final key = _formatMonthKey(cursor);
      if (t.isVacated &&
          t.vacatedMonth != null &&
          key.compareTo(t.vacatedMonth!) > 0) {
        break;
      }
      final charged = _getRentForSingleMonth(t, key);
      final paid = _getPaidForSingleMonth(t.id, key);
      arrears += (charged - paid);
      cursor = DateTime(cursor.year, cursor.month + 1);
    }
    return arrears > 0 ? arrears : 0;
  }

  String _encodeAllData() {
    final data = {
      'app': 'EasyRentTracker',
      'version': 3,
      'exportedAt': DateTime.now().toIso8601String(),
      'tenants': _tenants.map((t) => t.toJson()).toList(),
      'payments': _payments.map((month, records) => MapEntry(
            month,
            records.map((tId, rec) => MapEntry(tId, rec.toJson())),
          )),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  bool _applyJsonData(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic> || !decoded.containsKey('tenants')) {
        return false;
      }

      final List<dynamic> tenantList = decoded['tenants'] ?? [];
      final Map<String, dynamic> paymentMap = decoded['payments'] ?? {};

      final loadedTenants = tenantList.map((e) => Tenant.fromJson(e)).toList();
      final loadedPayments = paymentMap.map((month, records) {
        final Map<String, dynamic> tenantRecords =
            Map<String, dynamic>.from(records);
        return MapEntry(
          month,
          tenantRecords.map(
            (tId, rec) => MapEntry(
              tId,
              PaymentRecord.fromJson(Map<String, dynamic>.from(rec)),
            ),
          ),
        );
      });

      setState(() {
        _tenants = loadedTenants;
        _payments = loadedPayments;
      });
      _saveData();
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      _applyJsonData(raw);
    } else {
      _tenants = [
        Tenant(
          id: '1',
          name: 'Rahul Sharma',
          room: '101-A',
          phone: '9876543210',
          monthlyRent: 4000,
          dueDay: 5,
          securityDeposit: 2000,
          depositPaid: 2000,
          startMonth: _monthKey,
        ),
      ];
      _saveData();
    }
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, _encodeAllData());
  }

  Future<void> _exportBackupFile() async {
    try {
      final directory = await getTemporaryDirectory();
      final now = DateTime.now();
      final fileName =
          'easyrent_backup_${now.year}_${now.month}_${now.day}.json';
      final file = File('${directory.path}/$fileName');

      await file.writeAsString(_encodeAllData());

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'EasyRent Tracker Backup ($fileName)',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error creating backup file: $e')),
      );
    }
  }

  Future<void> _importBackupFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.any);

      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final content = await file.readAsString();
        final success = _applyJsonData(content);

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? 'Backup restored successfully!'
                  : 'Invalid backup file selected.',
            ),
            backgroundColor:
                success ? Colors.green.shade700 : Colors.red.shade700,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to import file: $e')),
      );
    }
  }

  void _showPasteBackupDialog() {
    final pasteCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Paste Backup Code'),
        content: TextField(
          controller: pasteCtrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'Paste your copied JSON backup data here...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final success = _applyJsonData(pasteCtrl.text.trim());
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    success
                        ? 'Data restored successfully!'
                        : 'Invalid backup code.',
                  ),
                ),
              );
            },
            child: const Text('Restore'),
          ),
        ],
      ),
    );
  }

  void _showBackupMenu() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Backup & Restore Data',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Export your rent and deposit records so you never lose data when switching phones.',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
              const Divider(height: 24),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.blue.shade50,
                  child: Icon(Icons.upload_file, color: Colors.blue.shade700),
                ),
                title: const Text('Export Backup File (.json)'),
                subtitle: const Text('Save to Google Drive, WhatsApp, or Phone'),
                onTap: () {
                  Navigator.pop(context);
                  _exportBackupFile();
                },
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.green.shade50,
                  child: Icon(Icons.download_for_offline,
                      color: Colors.green.shade700),
                ),
                title: const Text('Import Backup File (.json)'),
                subtitle: const Text('Restore records from a saved backup file'),
                onTap: () {
                  Navigator.pop(context);
                  _importBackupFile();
                },
              ),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                            ClipboardData(text: _encodeAllData()));
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Backup code copied to clipboard!'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy Text'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _showPasteBackupDialog();
                      },
                      icon: const Icon(Icons.paste, size: 18),
                      label: const Text('Paste Text'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Monthly Report Sheet (No final total at bottom as requested)
  void _showMonthlyReportSheet() {
    final activeTenants = _tenants
        .where((t) => _isTenantVisibleInMonth(t, _monthKey))
        .toList();

    final buffer = StringBuffer();
    buffer.writeln('*RENT REPORT — $_monthDisplay*');
    buffer.writeln('------------------------------');

    if (activeTenants.isEmpty) {
      buffer.writeln('No tenant records for this month.');
    } else {
      for (final t in activeTenants) {
        final prevArrears = _getPreviousArrears(t, _selectedMonth);
        final currentCharged = _getRentForSingleMonth(t, _monthKey);
        final totalPayable = prevArrears + currentCharged;
        final paid = _getPaidForSingleMonth(t.id, _monthKey);
        final balance = (totalPayable - paid).clamp(0, totalPayable);

        String status;
        if (t.isVacated && t.vacatedMonth == _monthKey) {
          status = 'VACATED (${t.vacateSummary ?? "Settled"})';
        } else if (balance == 0) {
          status = 'PAID (₹$paid)';
        } else if (paid > 0) {
          status = 'PARTIAL (Paid: ₹$paid | Due: ₹$balance)';
        } else {
          status = 'DUE: ₹$balance';
        }

        final arrearsNote =
            prevArrears > 0 ? ' [Incl. Prev Due: ₹$prevArrears]' : '';
        buffer.writeln('• ${t.name} (${t.room}): $status$arrearsNote');
      }
    }

    final reportText = buffer.toString().trim();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Monthly Report ($_monthDisplay)',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 320),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    reportText,
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 13, height: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: reportText));
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Report copied to clipboard!')),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy Report'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        Share.share(reportText);
                      },
                      icon: const Icon(Icons.share, size: 18),
                      label: const Text('Share Report'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getLastUpdated(String tenantId) {
    return _payments[_monthKey]?[tenantId]?.lastUpdated ?? '';
  }

  // Distributes a payment across oldest unpaid months first, then current month
  void _recordPaymentWithArrears(Tenant tenant, int amountAdded) {
    if (amountAdded <= 0) return;
    final now = DateTime.now();
    final dateStr = '${now.day}/${now.month}/${now.year}';
    int remaining = amountAdded;

    setState(() {
      final start = _parseMonthKey(tenant.startMonth);
      DateTime cursor = DateTime(start.year, start.month);

      // 1. Settle previous unpaid months first
      while (cursor.isBefore(_selectedMonth) && remaining > 0) {
        final key = _formatMonthKey(cursor);
        final charged = _getRentForSingleMonth(tenant, key);
        final alreadyPaid = _getPaidForSingleMonth(tenant.id, key);
        final due = charged - alreadyPaid;

        if (due > 0) {
          final payNow = remaining >= due ? due : remaining;
          _payments.putIfAbsent(key, () => {});
          final existingCustom = _payments[key]![tenant.id]?.customRent;
          _payments[key]![tenant.id] = PaymentRecord(
            paidAmount: alreadyPaid + payNow,
            customRent: existingCustom,
            lastUpdated: dateStr,
          );
          remaining -= payNow;
        }
        cursor = DateTime(cursor.year, cursor.month + 1);
      }

      // 2. Apply any remaining money to the currently selected month
      if (remaining > 0) {
        _payments.putIfAbsent(_monthKey, () => {});
        final currentPaid = _getPaidForSingleMonth(tenant.id, _monthKey);
        final existingCustom = _payments[_monthKey]![tenant.id]?.customRent;
        _payments[_monthKey]![tenant.id] = PaymentRecord(
          paidAmount: currentPaid + remaining,
          customRent: existingCustom,
          lastUpdated: dateStr,
        );
      }
    });
    _saveData();
  }

  void _resetCurrentMonthPayment(Tenant tenant) {
    setState(() {
      _payments.putIfAbsent(_monthKey, () => {});
      final existingCustom = _payments[_monthKey]![tenant.id]?.customRent;
      _payments[_monthKey]![tenant.id] = PaymentRecord(
        paidAmount: 0,
        customRent: existingCustom,
        lastUpdated: '',
      );
    });
    _saveData();
  }

  void _updateDeposit(Tenant tenant, int newDepositPaid, int newTotalDeposit) {
    final index = _tenants.indexWhere((t) => t.id == tenant.id);
    if (index == -1) return;

    setState(() {
      _tenants[index] = tenant.copyWith(
        securityDeposit: newTotalDeposit.clamp(0, 10000000),
        depositPaid: newDepositPaid.clamp(0, newTotalDeposit),
      );
    });
    _saveData();
  }

  void _changeMonth(int offset) {
    setState(() {
      _selectedMonth =
          DateTime(_selectedMonth.year, _selectedMonth.month + offset);
    });
  }

  // Monthly Rent Payment Dialog (Includes Carried Forward Arrears)
  void _showRentPaymentDialog(Tenant tenant) {
    final prevArrears = _getPreviousArrears(tenant, _selectedMonth);
    final currentCharged = _getRentForSingleMonth(tenant, _monthKey);
    final currentPaid = _getPaidForSingleMonth(tenant.id, _monthKey);
    final totalPayable = prevArrears + currentCharged;
    final balance = (totalPayable - currentPaid).clamp(0, totalPayable);

    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rent — ${tenant.name} (${tenant.room})'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Month: $_monthDisplay'),
            const SizedBox(height: 6),
            if (prevArrears > 0)
              Text(
                'Previous Month Arrears: ₹$prevArrears',
                style: TextStyle(
                    color: Colors.deepOrange.shade800,
                    fontWeight: FontWeight.w600),
              ),
            Text('$_monthDisplay Rent: ₹$currentCharged'),
            Text(
              'Paid in $_monthDisplay: ₹$currentPaid',
              style: const TextStyle(
                  color: Colors.green, fontWeight: FontWeight.w600),
            ),
            const Divider(),
            Text(
              'Total Balance Due: ₹$balance',
              style: const TextStyle(
                  color: Colors.red, fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Add Payment Received Now (₹)',
                border: OutlineInputBorder(),
                prefixText: '₹ ',
              ),
            ),
          ],
        ),
        actions: [
          if (currentPaid > 0)
            TextButton(
              onPressed: () {
                _resetCurrentMonthPayment(tenant);
                Navigator.pop(context);
              },
              child: const Text('Reset This Month',
                  style: TextStyle(color: Colors.red)),
            ),
          if (balance > 0)
            TextButton(
              onPressed: () {
                _recordPaymentWithArrears(tenant, balance);
                Navigator.pop(context);
              },
              child: Text('Pay Full (₹$balance)'),
            ),
          FilledButton(
            onPressed: () {
              final added = int.tryParse(controller.text.trim()) ?? 0;
              if (added > 0) {
                _recordPaymentWithArrears(tenant, added);
              }
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // Vacate & Mid-Month 30-Day Editable Settlement Dialog
  void _showVacateSettlementDialog(Tenant tenant) {
    final prevArrears = _getPreviousArrears(tenant, _selectedMonth);
    final alreadyPaidThisMonth = _getPaidForSingleMonth(tenant.id, _monthKey);
    final defaultDays = DateTime.now().day.clamp(1, 30);
    final initialCalcRent =
        ((tenant.monthlyRent / 30.0) * defaultDays).round();

    final daysCtrl = TextEditingController(text: defaultDays.toString());
    final proratedRentCtrl =
        TextEditingController(text: initialCalcRent.toString());
    bool deductFromDeposit = tenant.depositPaid > 0;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final days = int.tryParse(daysCtrl.text.trim()) ?? 0;
          final proratedRent =
              int.tryParse(proratedRentCtrl.text.trim()) ?? 0;

          final totalRentOwed =
              (prevArrears + proratedRent - alreadyPaidThisMonth)
                  .clamp(0, 10000000);
          final depositAvailable = tenant.depositPaid;
          final netDifference = deductFromDeposit
              ? (depositAvailable - totalRentOwed)
              : -totalRentOwed;

          return AlertDialog(
            title: Text('Vacate Settlement — ${tenant.name}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Monthly Rent: ₹${tenant.monthlyRent} (₹${(tenant.monthlyRent / 30).toStringAsFixed(1)}/day)',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: daysCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Days Stayed (1-30)',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (val) {
                            final d = (int.tryParse(val) ?? 0).clamp(0, 31);
                            final calc =
                                ((tenant.monthlyRent / 30.0) * d).round();
                            setDialogState(() {
                              proratedRentCtrl.text = calc.toString();
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: proratedRentCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Calculated Rent (Editable)',
                            border: OutlineInputBorder(),
                            prefixText: '₹ ',
                          ),
                          onChanged: (_) => setDialogState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (prevArrears > 0)
                    Text('Previous Unpaid Arrears: + ₹$prevArrears'),
                  if (alreadyPaidThisMonth > 0)
                    Text('Already Paid in $_monthDisplay: - ₹$alreadyPaidThisMonth'),
                  Text(
                    'Net Rent Payable: ₹$totalRentOwed',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: deductFromDeposit,
                    onChanged: (v) =>
                        setDialogState(() => deductFromDeposit = v ?? false),
                    title: Text(
                      'Deduct rent from Security Deposit (₹$depositAvailable held)',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: netDifference >= 0
                          ? Colors.green.shade50
                          : Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: netDifference >= 0
                            ? Colors.green.shade200
                            : Colors.orange.shade200,
                      ),
                    ),
                    child: Text(
                      netDifference > 0
                          ? 'Refund to Tenant: ₹$netDifference'
                          : netDifference == 0
                              ? 'Fully Settled (₹0 Balance)'
                              : 'Collect from Tenant: ₹${netDifference.abs()}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: netDifference >= 0
                            ? Colors.green.shade900
                            : Colors.deepOrange.shade900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final now = DateTime.now();
                  final dateStr = '${now.day}/${now.month}/${now.year}';
                  final finalProrated =
                      int.tryParse(proratedRentCtrl.text.trim()) ?? 0;

                  // 1. Set current month's rent to the edited prorated amount
                  setState(() {
                    _payments.putIfAbsent(_monthKey, () => {});
                    _payments[_monthKey]![tenant.id] = PaymentRecord(
                      paidAmount: alreadyPaidThisMonth,
                      customRent: finalProrated,
                      lastUpdated: dateStr,
                    );
                  });

                  // 2. Mark all rent settled upon checkout
                  if (totalRentOwed > 0) {
                    _recordPaymentWithArrears(tenant, totalRentOwed);
                  }

                  // 3. Update tenant as Vacated and clear held deposit if adjusted
                  final idx = _tenants.indexWhere((t) => t.id == tenant.id);
                  if (idx != -1) {
                    final summary = netDifference > 0
                        ? '$days days (₹$finalProrated) • Refunded ₹$netDifference'
                        : netDifference == 0
                            ? '$days days (₹$finalProrated) • Settled via Deposit'
                            : '$days days (₹$finalProrated) • Collected ₹${netDifference.abs()}';

                    setState(() {
                      _tenants[idx] = _tenants[idx].copyWith(
                        isVacated: true,
                        vacatedMonth: _monthKey,
                        depositPaid: deductFromDeposit ? 0 : tenant.depositPaid,
                        vacateSummary: summary,
                      );
                    });
                  }
                  _saveData();
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Tenant checkout settled & archived!')),
                  );
                },
                child: const Text('Confirm Vacate'),
              ),
            ],
          );
        },
      ),
    );
  }

  // Security Deposit Collection Dialog
  void _showDepositDialog(Tenant tenant) {
    final depositBalance = (tenant.securityDeposit - tenant.depositPaid)
        .clamp(0, tenant.securityDeposit);
    final addDepositCtrl = TextEditingController();
    final totalDepositCtrl =
        TextEditingController(text: tenant.securityDeposit.toString());

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Security Deposit — ${tenant.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Collected: ₹${tenant.depositPaid} / ₹${tenant.securityDeposit}',
                style: const TextStyle(
                    color: Colors.green, fontWeight: FontWeight.w600),
              ),
              Text(
                'Pending Deposit: ₹$depositBalance',
                style: const TextStyle(
                    color: Colors.red, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: addDepositCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Add Deposit Received Now (₹)',
                  border: OutlineInputBorder(),
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: totalDepositCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Total Agreed Deposit Amount (₹)',
                  border: OutlineInputBorder(),
                  prefixText: '₹ ',
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (tenant.depositPaid > 0)
            TextButton(
              onPressed: () {
                final newTotal = int.tryParse(totalDepositCtrl.text.trim()) ??
                    tenant.securityDeposit;
                _updateDeposit(tenant, 0, newTotal);
                Navigator.pop(context);
              },
              child: const Text('Reset Paid (₹0)',
                  style: TextStyle(color: Colors.red)),
            ),
          TextButton(
            onPressed: () {
              final newTotal = int.tryParse(totalDepositCtrl.text.trim()) ??
                  tenant.securityDeposit;
              _updateDeposit(tenant, newTotal, newTotal);
              Navigator.pop(context);
            },
            child: const Text('Mark Full Paid'),
          ),
          FilledButton(
            onPressed: () {
              final newTotal = int.tryParse(totalDepositCtrl.text.trim()) ??
                  tenant.securityDeposit;
              final added = int.tryParse(addDepositCtrl.text.trim()) ?? 0;
              _updateDeposit(tenant, tenant.depositPaid + added, newTotal);
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // Add New Tenant Dialog (Defaults: Rent = 4000, Security Deposit = 2000)
  void _showAddTenantDialog() {
    final nameCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final rentCtrl = TextEditingController(text: '4000');
    final depositTotalCtrl = TextEditingController(text: '2000');
    final depositPaidCtrl = TextEditingController();
    final dueCtrl = TextEditingController(text: '5');

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add New Tenant'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tenant Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: roomCtrl,
                decoration: const InputDecoration(
                    labelText: 'Room / Bed No. (e.g. 101-A) *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'WhatsApp Phone Number (e.g. 9876543210)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: rentCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Monthly Rent (₹) *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: depositTotalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Security Deposit Amount (₹)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: depositPaidCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Deposit Paid Now (₹)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: dueCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Monthly Due Day (1-31)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final room = roomCtrl.text.trim();
              final rent = int.tryParse(rentCtrl.text.trim()) ?? 4000;
              final totalDep =
                  int.tryParse(depositTotalCtrl.text.trim()) ?? 2000;
              final paidDep = int.tryParse(depositPaidCtrl.text.trim()) ?? 0;
              final due = int.tryParse(dueCtrl.text.trim()) ?? 5;

              if (name.isNotEmpty && room.isNotEmpty && rent > 0) {
                setState(() {
                  _tenants.add(Tenant(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    name: name,
                    room: room,
                    phone: phoneCtrl.text.trim(),
                    monthlyRent: rent,
                    dueDay: due.clamp(1, 31),
                    securityDeposit: totalDep,
                    depositPaid: paidDep.clamp(0, totalDep),
                    startMonth: _monthKey,
                  ));
                });
                _saveData();
                Navigator.pop(context);
              }
            },
            child: const Text('Add Tenant'),
          ),
        ],
      ),
    );
  }

  String _buildReminderMessage(Tenant tenant) {
    final prevArrears = _getPreviousArrears(tenant, _selectedMonth);
    final currentCharged = _getRentForSingleMonth(tenant, _monthKey);
    final paid = _getPaidForSingleMonth(tenant.id, _monthKey);
    final totalPayable = prevArrears + currentCharged;
    final rentBalance = (totalPayable - paid).clamp(0, totalPayable);
    final depBalance = (tenant.securityDeposit - tenant.depositPaid)
        .clamp(0, tenant.securityDeposit);

    String msg = 'Hi ${tenant.name} (Room ${tenant.room}), ';
    if (rentBalance > 0) {
      if (prevArrears > 0) {
        msg +=
            'your total pending rent is ₹$rentBalance (₹$prevArrears previous balance + ₹$currentCharged for $_monthDisplay), due on the ${tenant.dueDay}th. ';
      } else if (paid > 0) {
        msg +=
            'we received ₹$paid towards your $_monthDisplay rent of ₹$currentCharged. Remaining rent balance is ₹$rentBalance. ';
      } else {
        msg +=
            'friendly reminder that your $_monthDisplay rent of ₹$currentCharged is due on the ${tenant.dueDay}th. ';
      }
    }

    if (depBalance > 0) {
      msg += 'Your pending security deposit balance is ₹$depBalance. ';
    }

    msg += 'Please share the payment confirmation once completed.';
    return msg;
  }

  Future<void> _sendWhatsAppReminder(Tenant tenant) async {
    final msg = _buildReminderMessage(tenant);
    String digitsOnly = tenant.phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (digitsOnly.isEmpty) {
      Clipboard.setData(ClipboardData(text: msg));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'No phone number saved. Reminder copied to clipboard instead!'),
        ),
      );
      return;
    }

    if (digitsOnly.length == 10) {
      digitsOnly = '91$digitsOnly';
    }

    final whatsappUri = Uri.parse(
      'https://wa.me/$digitsOnly?text=${Uri.encodeComponent(msg)}',
    );

    try {
      final launched = await launchUrl(
        whatsappUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        Clipboard.setData(ClipboardData(text: msg));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Could not open WhatsApp. Reminder copied to clipboard!'),
          ),
        );
      }
    } catch (e) {
      Clipboard.setData(ClipboardData(text: msg));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Could not open WhatsApp. Reminder copied to clipboard!'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    int totalExpectedRent = 0;
    int totalCollectedRent = 0;
    int totalPendingRent = 0;
    int totalDepositHeld = 0;
    int totalDepositPending = 0;

    final monthTenants = _tenants
        .where((t) => _isTenantVisibleInMonth(t, _monthKey))
        .toList();

    for (final t in monthTenants) {
      final prevArrears = _getPreviousArrears(t, _selectedMonth);
      final currentCharged = _getRentForSingleMonth(t, _monthKey);
      final totalPayable = prevArrears + currentCharged;
      final paid = _getPaidForSingleMonth(t.id, _monthKey);

      totalExpectedRent += totalPayable;
      totalCollectedRent += paid;
      totalPendingRent += (totalPayable - paid).clamp(0, totalPayable);

      if (!t.isVacated) {
        totalDepositHeld += t.depositPaid;
        totalDepositPending +=
            (t.securityDeposit - t.depositPaid).clamp(0, t.securityDeposit);
      }
    }

    final filteredTenants = monthTenants.where((t) {
      final prevArrears = _getPreviousArrears(t, _selectedMonth);
      final currentCharged = _getRentForSingleMonth(t, _monthKey);
      final totalPayable = prevArrears + currentCharged;
      final paid = _getPaidForSingleMonth(t.id, _monthKey);
      final balance = (totalPayable - paid).clamp(0, totalPayable);
      final depDue = t.securityDeposit - t.depositPaid;

      if (_filter == 'vacated') {
        if (!t.isVacated) return false;
      } else {
        if (_filter == 'paid' && balance > 0) return false;
        if (_filter == 'partial' && (paid == 0 || balance == 0)) return false;
        if (_filter == 'due' && balance == 0) return false;
        if (_filter == 'deposit_due' && (t.isVacated || depDue <= 0)) {
          return false;
        }
      }

      final q = _searchQuery.toLowerCase();
      return t.name.toLowerCase().contains(q) ||
          t.room.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'EasyRent',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        actions: [
          IconButton(
            onPressed: () => _changeMonth(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Center(
            child: Text(
              _monthDisplay,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
          IconButton(
            onPressed: () => _changeMonth(1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            onPressed: _showMonthlyReportSheet,
            tooltip: 'Monthly Report',
            icon: const Icon(Icons.description_outlined,
                color: Color(0xFF0F172A)),
          ),
          IconButton(
            onPressed: _showBackupMenu,
            tooltip: 'Backup & Restore',
            icon: const Icon(Icons.cloud_sync_outlined,
                color: Color(0xFF2563EB)),
          ),
        ],
      ),
      body: Column(
        children: [
          // Expected Rent, Collected & Pending Cards (Kept Expected Rent)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Row(
              children: [
                _buildStatCard('Expected Rent', '₹$totalExpectedRent',
                    Colors.blue.shade800),
                const SizedBox(width: 8),
                _buildStatCard(
                    'Collected', '₹$totalCollectedRent', Colors.green.shade700),
                const SizedBox(width: 8),
                _buildStatCard(
                    'Pending Rent', '₹$totalPendingRent', Colors.red.shade700),
              ],
            ),
          ),

          // Security Deposit Summary Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.indigo.shade100),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.shield_outlined,
                          size: 18, color: Colors.indigo.shade800),
                      const SizedBox(width: 6),
                      Text(
                        'Deposit Held: ₹$totalDepositHeld',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Colors.indigo.shade900,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'Deposit Pending: ₹$totalDepositPending',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: totalDepositPending > 0
                          ? Colors.red.shade700
                          : Colors.green.shade800,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Search Box
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search by tenant name or room...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _buildFilterChip('all', 'All'),
                const SizedBox(width: 8),
                _buildFilterChip('due', 'Rent Due'),
                const SizedBox(width: 8),
                _buildFilterChip('partial', 'Partial Rent'),
                const SizedBox(width: 8),
                _buildFilterChip('paid', 'Rent Paid'),
                const SizedBox(width: 8),
                _buildFilterChip('deposit_due', 'Deposit Due'),
                const SizedBox(width: 8),
                _buildFilterChip('vacated', 'Vacated'),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // Tenant List
          Expanded(
            child: filteredTenants.isEmpty
                ? const Center(child: Text('No matching tenants found.'))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: filteredTenants.length,
                    itemBuilder: (context, index) {
                      final t = filteredTenants[index];
                      final prevArrears = _getPreviousArrears(t, _selectedMonth);
                      final currentCharged =
                          _getRentForSingleMonth(t, _monthKey);
                      final totalPayable = prevArrears + currentCharged;
                      final paid = _getPaidForSingleMonth(t.id, _monthKey);
                      final balance =
                          (totalPayable - paid).clamp(0, totalPayable);

                      final isPaid = balance == 0;
                      final isPartial = paid > 0 && balance > 0;

                      final depBalance = (t.securityDeposit - t.depositPaid)
                          .clamp(0, t.securityDeposit);
                      final isDepPaid =
                          t.securityDeposit > 0 && depBalance == 0;

                      Color badgeColor = Colors.red.shade700;
                      Color badgeBg = Colors.red.shade50;
                      String statusText = 'Due: ₹$balance';

                      if (t.isVacated) {
                        badgeColor = Colors.blueGrey.shade800;
                        badgeBg = Colors.blueGrey.shade100;
                        statusText = 'Vacated';
                      } else if (isPaid) {
                        badgeColor = Colors.green.shade800;
                        badgeBg = Colors.green.shade50;
                        statusText = '✓ Rent Paid';
                      } else if (isPartial) {
                        badgeColor = Colors.orange.shade900;
                        badgeBg = Colors.orange.shade50;
                        statusText = 'Partial • Due: ₹$balance';
                      }

                      return Card(
                        color: t.isVacated ? Colors.grey.shade50 : Colors.white,
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Colors.grey.shade200),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        t.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.indigo.shade50,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          t.room,
                                          style: TextStyle(
                                            color: Colors.indigo.shade800,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      if (!t.isVacated)
                                        TextButton(
                                          onPressed: () =>
                                              _showVacateSettlementDialog(t),
                                          style: TextButton.styleFrom(
                                            foregroundColor:
                                                Colors.deepOrange.shade700,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          child: const Text('Vacate',
                                              style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600)),
                                        ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            size: 20),
                                        color: Colors.grey,
                                        onPressed: () {
                                          setState(() => _tenants.removeWhere(
                                              (x) => x.id == t.id));
                                          _saveData();
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Text(
                                'Rent: ₹$currentCharged/mo • Paid: ₹$paid • Due Day: ${t.dueDay}',
                                style: TextStyle(
                                    color: Colors.grey.shade700, fontSize: 13),
                              ),
                              if (prevArrears > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'Carried Forward Previous Due: ₹$prevArrears',
                                    style: TextStyle(
                                      color: Colors.red.shade700,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 4),
                              if (t.isVacated && t.vacateSummary != null)
                                Text(
                                  'Checkout: ${t.vacateSummary}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.blueGrey.shade700,
                                  ),
                                )
                              else
                                Row(
                                  children: [
                                    Icon(
                                      isDepPaid
                                          ? Icons.verified_user
                                          : Icons
                                              .account_balance_wallet_outlined,
                                      size: 14,
                                      color: isDepPaid
                                          ? Colors.green.shade700
                                          : Colors.blueGrey,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      t.securityDeposit == 0
                                          ? 'Deposit: Not set'
                                          : isDepPaid
                                              ? 'Deposit: ₹${t.securityDeposit} (Fully Paid)'
                                              : 'Deposit: ₹${t.depositPaid} / ₹${t.securityDeposit} (Due: ₹$depBalance)',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: depBalance > 0
                                            ? Colors.orange.shade900
                                            : Colors.teal.shade700,
                                      ),
                                    ),
                                  ],
                                ),
                              if (_getLastUpdated(t.id).isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'Last payment: ${_getLastUpdated(t.id)}',
                                    style: TextStyle(
                                        color: Colors.grey.shade500,
                                        fontSize: 11.5),
                                  ),
                                ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: badgeBg,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      statusText,
                                      style: TextStyle(
                                        color: badgeColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  if (!t.isVacated)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (!isPaid || depBalance > 0)
                                          IconButton.filledTonal(
                                            onPressed: () =>
                                                _sendWhatsAppReminder(t),
                                            tooltip: 'Send WhatsApp Reminder',
                                            style: IconButton.styleFrom(
                                              backgroundColor:
                                                  Colors.green.shade50,
                                              foregroundColor:
                                                  Colors.green.shade800,
                                            ),
                                            icon: const Icon(
                                                Icons.chat_outlined,
                                                size: 18),
                                          ),
                                        const SizedBox(width: 4),
                                        OutlinedButton(
                                          onPressed: () =>
                                              _showDepositDialog(t),
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10),
                                          ),
                                          child: const Text('Deposit',
                                              style: TextStyle(fontSize: 12.5)),
                                        ),
                                        const SizedBox(width: 6),
                                        FilledButton.tonal(
                                          onPressed: () =>
                                              _showRentPaymentDialog(t),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12),
                                          ),
                                          child: const Text('Record Rent',
                                              style: TextStyle(fontSize: 12.5)),
                                        ),
                                      ],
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddTenantDialog,
        icon: const Icon(Icons.person_add),
        label: const Text('Add Tenant'),
      ),
    );
  }

  Widget _buildStatCard(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final selected = _filter == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = key),
    );
  }
}
