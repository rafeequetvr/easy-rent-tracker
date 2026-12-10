import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/room.dart';
import '../models/tenant.dart';
import '../models/expense.dart';
import '../models/log_entry.dart';
import '../services/auth_service.dart';
import '../services/storage_service.dart';
import '../widgets/room_card.dart';
import '../widgets/expense_card.dart';
import '../widgets/summary_chips.dart';
import '../widgets/partner_dialog.dart';
import '../widgets/vacate_dialog.dart';
import '../widgets/bed_sheet_dialog.dart';
import '../widgets/report_backup_dialogs.dart';
import '../widgets/form_dialogs.dart';
import 'lock_screen.dart';

const _appVersion = 'v1.4.0';
const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _red = Color(0xFFDC2626);
const _purple = Color(0xFF7C3AED);
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

int _i(dynamic v, int d) => int.tryParse('$v') ?? d;
String _s(dynamic v, [String d = '']) => v == null ? d : '$v';
String _key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
String _iso(DateTime d) => '${_key(d)}-${d.day.toString().padLeft(2, '0')}';
String _fmt(String iso) {
  final p = iso.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
}
String _csv(String s) => '"${s.replaceAll('"', '""')}"';

class PropertyHome extends StatefulWidget {
  final void Function(bool isDark)? onThemeChanged;
  const PropertyHome({super.key, this.onThemeChanged});
  @override
  State<PropertyHome> createState() => _PropertyHomeState();
}

class _PropertyHomeState extends State<PropertyHome>
    with WidgetsBindingObserver {
  final _authService = AuthService();

  List<RoomModel> _rooms = [];
  List<Tenant> _tenants = [];
  List<ExpenseItem> _expenses = [];
  List<LogEntry> _logs = [];
  Map<String, Map<String, dynamic>> _payments = {};
  List> _partnerTxns = [];
  String _partnerName = 'Partner';
  String _lastBackup = 'Never', _appPin = '1234', _tab = 'rooms';
  bool _lockEnabled = false, _isLocked = false, _darkMode = false;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _selectedFloor;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive) &&
        _lockEnabled &&
        !_isLocked) {
      setState(() => _isLocked = true);
    } else if (state == AppLifecycleState.resumed) {
      _runAutoVacate(showNotice: true);
    }
  }

  String get _mKey => _key(_month);
  String get _mName => '${_months[_month.month - 1]} ${_month.year}';
  String get _pLabel =>
      _partnerName.trim().isEmpty ? 'Partner' : _partnerName.trim();
  String _whoLabel(String by) => by == 'partner' ? _pLabel : 'Me';
  String _id() => '${DateTime.now().microsecondsSinceEpoch}${_seq++}';
  void _msg(String t) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
  }

  String _nowStamp() {
    final n = DateTime.now(), h = n.hour % 12 == 0 ? 12 : n.hour % 12;
    return '${n.day}/${n.month}/${n.year} $h:${n.minute.toString().padLeft(2, '0')} ${n.hour >= 12 ? 'PM' : 'AM'}';
  }

  void _addLog(String title, String sub, String type, {String tenantId = ''}) {
    _logs.insert(
      0,
      LogEntry(
        id: _id(),
        title: title,
        subtitle: sub,
        type: type,
        time: _nowStamp(),
        monthKey: _mKey,
        tenantId: tenantId,
      ),
    );
    if (_logs.length > 500) _logs.removeRange(500, _logs.length);
  }

  void _recordPartnerTxn({
    required String kind,
    required int amount,
    required String monthKey,
    String tenantId = '',
    String note = '',
  }) {
    if (amount <= 0) return;
    _partnerTxns.insert(0, {
      'id': _id(),
      'kind': kind,
      'amount': amount,
      'monthKey': monthKey,
      'tenantId': tenantId,
      'note': note,
      'time': _nowStamp(),
    });
    if (_partnerTxns.length > 1000) {
      _partnerTxns.removeRange(1000, _partnerTxns.length);
    }
  }

  int _partnerCollectedInMonth(String k, {String? kind}) => _partnerTxns
      .where((x) =>
          x['monthKey'] == k &&
          (kind == null
              ? (x['kind'] == 'rent' || x['kind'] == 'deposit')
              : x['kind'] == kind))
      .fold(0, (a, x) => a + _i(x['amount'], 0));

  int _partnerHandoverInMonth(String k) => _partnerTxns
      .where((x) => x['monthKey'] == k && x['kind'] == 'handover')
      .fold(0, (a, x) => a + _i(x['amount'], 0));

  int _partnerExpensesInMonth(String k) => _expenses
      .where((e) => e.monthKey == k && e.paidBy == 'partner')
      .fold(0, (a, e) => a + e.amount);

  int _partnerNetOverall() {
    final totalCol = _partnerTxns
        .where((x) => x['kind'] == 'rent' || x['kind'] == 'deposit')
        .fold(0, (a, x) => a + _i(x['amount'], 0));
    final totalHand = _partnerTxns
        .where((x) => x['kind'] == 'handover')
        .fold(0, (a, x) => a + _i(x['amount'], 0));
    final totalExp = _expenses
        .where((e) => e.paidBy == 'partner')
        .fold(0, (a, e) => a + e.amount);
    return totalCol - totalExp - totalHand;
  }

  int _paid(Tenant t, [String? k]) =>
      _i(_payments[k ?? _mKey]?[t.id]?['paid'], 0);
  int _rent(Tenant t, [String? k]) =>
      _i(_payments[k ?? _mKey]?[t.id]?['rent'], t.monthlyRent);

  void _setPaid(Tenant t, int paid, [String? k]) {
    final key = k ?? _mKey;
    _payments.putIfAbsent(key, () => {})[t.id] = {
      'paid': paid,
      'rent': _rent(t, key),
    };
  }

  void _setRent(Tenant t, int customRent, [String? k]) {
    final key = k ?? _mKey;
    _payments.putIfAbsent(key, () => {})[t.id] = {
      'paid': _paid(t, key),
      'rent': customRent,
    };
  }

  DateTime _lastDueDate(Tenant t, DateTime refDate) {
    final clean = DateTime(refDate.year, refDate.month, refDate.day);
    final lastThis = DateTime(clean.year, clean.month + 1, 0).day;
    final thisDue = DateTime(
      clean.year,
      clean.month,
      t.dueDay > lastThis ? lastThis : t.dueDay,
    );
    if (!clean.isBefore(thisDue)) return thisDue;
    final prevYear = clean.month == 1 ? clean.year - 1 : clean.year;
    final prevMonth = clean.month == 1 ? 12 : clean.month - 1;
    final lastPrev = DateTime(prevYear, prevMonth + 1, 0).day;
    return DateTime(
      prevYear,
      prevMonth,
      t.dueDay > lastPrev ? lastPrev : t.dueDay,
    );
  }

  int _daysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    final d = b.difference(a).inDays;
    return d < 0 ? 0 : d;
  }

  List<String> _prevMonths(Tenant t, String k) {
    if (t.joined.length < 7 || k.length < 7) return const [];
    if (t.joined.compareTo(k) >= 0) return const [];
    final sy = int.tryParse(t.joined.substring(0, 4));
    final sm = int.tryParse(t.joined.substring(5, 7));
    final ey = int.tryParse(k.substring(0, 4));
    final em = int.tryParse(k.substring(5, 7));
    if (sy == null || sm == null || ey == null || em == null) return const [];
    final res = <String>[];
    var y = sy, m = sm, guard = 0;
    while ((y < ey || (y == ey && m < em)) && guard < 240) {
      final mk = '$y-${m.toString().padLeft(2, '0')}';
      if (t.activeIn(mk)) res.add(mk);
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
      guard++;
    }
    return res;
  }

  int _prevDueRaw(Tenant t, [String? k]) {
    final key = k ?? _mKey;
    final months = _prevMonths(t, key);
    if (months.isEmpty) return 0;
    var totalRent = 0, totalPaid = 0;
    for (final m in months) {
      totalRent += _rent(t, m);
      totalPaid += _paid(t, m);
    }
    final diff = totalRent - totalPaid;
    return diff > 0 ? diff : 0;
  }

  int _prevDueRemaining(Tenant t, [String? k]) {
    final key = k ?? _mKey;
    final prev = _prevDueRaw(t, key);
    if (prev == 0) return 0;
    final rem = prev - _paid(t, key);
    return rem > 0 ? rem : 0;
  }

  int _curPaid(Tenant t, [String? k]) {
    final key = k ?? _mKey;
    final afterPrev = _paid(t, key) - _prevDueRaw(t, key);
    return afterPrev > 0 ? afterPrev : 0;
  }

  int _curRentRemaining(Tenant t, [String? k]) {
    final key = k ?? _mKey;
    final rem = _rent(t, key) - _curPaid(t, key);
    return rem > 0 ? rem : 0;
  }

  int _totalDue(Tenant t, [String? k]) {
    final key = k ?? _mKey;
    return _prevDueRemaining(t, key) + _curRentRemaining(t, key);
  }

  DateTime _due(Tenant t, String k) {
    final y = int.parse(k.substring(0, 4)),
        m = int.parse(k.substring(5)),
        last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, t.dueDay > last ? last : t.dueDay);
  }

  bool _overdue(Tenant t, String k) {
    if (_prevDueRemaining(t, k) > 0) return true;
    return _curRentRemaining(t, k) > 0 && !DateTime.now().isBefore(_due(t, k));
  }

  String _lateText(Tenant t) {
    final prevRem = _prevDueRemaining(t, _mKey);
    final curRem = _curRentRemaining(t, _mKey);
    final d = DateTime.now().difference(_due(t, _mKey)).inDays;
    if (prevRem > 0 && DateTime.now().isBefore(_due(t, _mKey))) {
      return 'Prev month due';
    }
    final base = d <= 0 ? 'Due today' : '$d days late';
    if (prevRem > 0 && curRem > 0) return 'Prev due + $base';
    if (prevRem > 0) return 'Prev month due';
    return base;
  }

  String _roomName(String id) =>
      _rooms.where((r) => r.id == id).map((r) => r.name).join();

  Map<String, dynamic> _vacateCalcFor(Tenant t, DateTime vDate,
      {DateTime? customFrom}) {
    final cleanV = DateTime(vDate.year, vDate.month, vDate.day);
    final fromDate = customFrom ?? _lastDueDate(t, cleanV);
    final vMonth = _key(cleanV);
    final dueInVMonth = _due(t, vMonth);
    final beforeDueInVMonth = cleanV.isBefore(dueInVMonth);

    final prevCutoffMonth = beforeDueInVMonth ? _key(fromDate) : vMonth;
    final prevDue = _prevDueRaw(t, prevCutoffMonth);
    final paidBefore = _paid(t, vMonth) +
        (beforeDueInVMonth ? _paid(t, _key(fromDate)) : 0);

    final days = _daysBetween(fromDate, cleanV);
    final perDay = t.monthlyRent / 30.0;
    final proRent = (perDay * days).round();

    return {
      'fromDate': fromDate,
      'vDate': cleanV,
      'vMonth': vMonth,
      'beforeDue': beforeDueInVMonth,
      'days': days,
      'perDay': perDay,
      'proRent': proRent,
      'prevDue': prevDue,
      'paidNow': paidBefore,
    };
  }

  void _runAutoVacate({bool showNotice = false}) {
    final todayIso = _iso(DateTime.now());
    var count = 0;
    for (final t in _tenants) {
      if (t.autoVacate && !t.isVacated && t.vacateDate.isNotEmpty) {
        if (todayIso.compareTo(t.vacateDate) >= 0) {
          final vDate = DateTime.tryParse(t.vacateDate) ?? DateTime.now();
          final calc = _vacateCalcFor(t, vDate);
          final vMonth = calc['vMonth'] as String;
          final fromDate = calc['fromDate'] as DateTime;
          final beforeDue = calc['beforeDue'] as bool;
          final days = calc['days'] as int;
          final proRent = _rent(t, vMonth);
          final prevDue = calc['prevDue'] as int;
          final paidNow = calc['paidNow'] as int;

          if (beforeDue) _setRent(t, 0, _key(fromDate));

          var note =
              'Auto-vacated ${_fmt(t.vacateDate)} (${_fmt(_iso(fromDate))}→${_fmt(t.vacateDate)}, ${days}d)';
          if (t.autoSettleDeposit && t.depositPaid > 0) {
            final totalReq = prevDue + proRent;
            final dueBeforeDep = (totalReq - paidNow).clamp(0, 9999999);
            final adj = dueBeforeDep.clamp(0, t.depositPaid);
            final refund =
                (t.depositPaid - adj) + (paidNow - totalReq).clamp(0, 9999999);
            final balAfterDep = dueBeforeDep - adj;
            if (adj > 0) _setPaid(t, _paid(t, vMonth) + adj, vMonth);
            t.depositPaid = 0;
            note += balAfterDep > 0
                ? ' • Dep Adj ₹$adj • Due ₹$balAfterDep'
                : ' • Dep Adj ₹$adj • Refund ₹$refund';
          }
          t.lastMonth = vMonth;
          t.isVacated = true;
          t.autoVacate = false;
          t.vacateNote = note;
          _addLog(
            'Auto-Vacated: ${t.name}',
            '${_roomName(t.roomId)} (Bed ${t.bedIndex + 1}) • $note',
            'info',
            tenantId: t.id,
          );
          count++;
        }
      }
    }
    if (count > 0) {
      _saveData();
      if (showNotice) {
        _msg('$count tenant${count > 1 ? 's' : ''} auto-vacated today.');
      }
    }
  }

  MonthSummary _summary([String? k]) {
    final key = k ?? _mKey, s = MonthSummary();
    for (final t in _tenants.where((t) => t.activeIn(key))) {
      final r = _rent(t, key);
      final p = _paid(t, key);
      final prevRaw = _prevDueRaw(t, key);
      final prevRem = _prevDueRemaining(t, key);
      final curRem = _curRentRemaining(t, key);

      s.expected += r;
      s.prevDue += prevRaw;
      s.collected += p;
      s.depHeld += t.depositPaid;
      if (t.occupiesBedIn(key)) {
        s.depPending +=
            (t.depositAmount - t.depositPaid).clamp(0, t.depositAmount);
      }

      s.overdue += prevRem;
      final curOverdue = curRem > 0 && !DateTime.now().isBefore(_due(t, key));
      if (curOverdue) {
        s.overdue += curRem;
      } else {
        s.upcoming += curRem;
      }
      if (prevRem > 0 || curOverdue) s.overdueList.add(t);
    }
    s.expenses = _expenses
        .where((e) => e.monthKey == key)
        .fold(0, (a, e) => a + e.amount);
    return s;
  }

  Future<void> _biometricUnlock() async {
    final ok = await _authService.authenticate();
    if (ok && mounted) setState(() => _isLocked = false);
  }

  Future<void> _saveLock() async {
    await StorageService.saveSettings(
        pin: _appPin, lock: _lockEnabled, dark: _darkMode);
  }

  Map<String, dynamic> _backupMap() => {
        'app': 'EasyRent_Tracker',
        'version': 6,
        'appVersion': _appVersion,
        'partnerName': _pLabel,
        'lastBackupTime': _lastBackup,
        'rooms': _rooms.map((r) => r.toJson()).toList(),
        'tenants': _tenants.map((t) => t.toJson()).toList(),
        'expenses': _expenses.map((e) => e.toJson()).toList(),
        'logs': _logs.map((l) => l.toJson()).toList(),
        'payments': _payments,
        'partnerTxns': _partnerTxns,
      };

  Future<void> _saveData() async {
    if (mounted) setState(() {});
    try {
      await StorageService.saveRawData(jsonEncode(_backupMap()));
    } catch (e) {
      _msg('Could not save data: $e');
    }
  }

  Future<void> _loadData() async {
    final settings = await StorageService.loadSettings();
    _appPin = _s(settings['pin'], '1234');
    _lockEnabled = settings['lock'] == true;
    _darkMode = settings['dark'] == true;
    final legacy = settings['hasPin'] != true;

    final raw = await StorageService.loadRawData();
    if (raw != null) {
      _importJson(raw, silent: true, save: false, legacyLock: legacy);
    }
    if (legacy) await _saveLock();
    _runAutoVacate(showNotice: false);
    if (!mounted) return;
    setState(() => _isLocked = _lockEnabled);
    if (_lockEnabled) _biometricUnlock();
  }

  bool _importJson(String raw,
      {bool silent = false, bool save = true, bool legacyLock = false}) {
    try {
      final d = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
          (d[k] as List? ?? [])
              .whereType()
              .map((e) => f(Map<String, dynamic>.from(e)))
              .toList();
      final rooms = list('rooms', RoomModel.fromJson),
          tenants = list('tenants', Tenant.fromJson);
      final expenses = list('expenses', ExpenseItem.fromJson),
          logs = list('logs', LogEntry.fromJson);
      final pay = <String, Map<String, dynamic>>{};
      (d['payments'] as Map? ?? {}).forEach((m, v) {
        if (v is Map) {
          pay['$m'] = {
            for (final e in v.entries)
              if (e.value is Map)
                '${e.key}': Map<String, dynamic>.from(e.value as Map)
          };
        }
      });
      final pTxns = (d['partnerTxns'] as List? ?? [])
          .whereType()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      for (final t in tenants.where((t) => t.joined.isEmpty)) {
        final ks = pay.entries
            .where((e) => e.value.containsKey(t.id))
            .map((e) => e.key)
            .toList()
          ..sort();
        t.joined = ks.isEmpty ? _key(DateTime.now()) : ks.first;
      }
      _rooms = rooms;
      _tenants = tenants;
      _expenses = expenses;
      _logs = logs;
      _payments = pay;
      _partnerTxns = pTxns;
      if (d['partnerName'] != null && '${d['partnerName']}'.trim().isNotEmpty) {
        _partnerName = '${d['partnerName']}'.trim();
      }
      if (d['lastBackupTime'] != null) _lastBackup = '${d['lastBackupTime']}';
      if (legacyLock) {
        _lockEnabled = d['lockEnabled'] == true;
        _appPin = _s(d['appPin'], '1234');
      }
      if (save) {
        _addLog('Backup Restored', '${_rooms.length} rooms restored', 'info');
        _saveData();
      }
      if (!silent) _msg('Backup restored successfully!');
      return true;
    } catch (_) {
      if (!silent) _msg('Invalid backup code!');
      return false;
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Yes')),
          ],
        ),
      ) ??
      false;

  void _openPartner() {
    showDialog(
      context: context,
      builder: (_) => PartnerDialog(
        partnerName: _pLabel,
        monthName: _mName,
        monthRent: _partnerCollectedInMonth(_mKey, kind: 'rent'),
        monthDeposit: _partnerCollectedInMonth(_mKey, kind: 'deposit'),
        monthExpense: _partnerExpensesInMonth(_mKey),
        monthHandover: _partnerHandoverInMonth(_mKey),
        overallNet: _partnerNetOverall(),
        recentTxns: _partnerTxns.take(6).toList(),
        onSaveName: (newName) {
          _partnerName = newName;
          _saveData();
        },
        onRecordHandover: (amt, note) {
          _recordPartnerTxn(
              kind: 'handover', amount: amt, monthKey: _mKey, note: note);
          _addLog('Partner Handover: ₹$amt',
              'From $_pLabel${note.isNotEmpty ? ' ($note)' : ''} • $_mName', 'rent');
          _saveData();
        },
        onMessage: _msg,
      ),
    );
  }

  Future<void> _deleteExpense(ExpenseItem e) async {
    if (!await _confirm('Delete expense?', '${e.title} • ₹${e.amount}')) return;
    _expenses.removeWhere((x) => x.id == e.id);
    _addLog('Expense Deleted: ${e.title}',
        '₹${e.amount} (${e.category}) • Paid by ${_whoLabel(e.paidBy)}', 'info');
    _saveData();
  }

  void _openExpense({ExpenseItem? exp}) {
    final today = DateTime.now();
    final defDate =
        _key(today) == _mKey ? today : DateTime(_month.year, _month.month);
    openExpenseFormDialog(
      context: context,
      exp: exp,
      defaultDate: defDate,
      partnerName: _pLabel,
      onMessage: _msg,
      onDelete: exp == null ? null : () => _deleteExpense(exp),
      onSave: (title, cat, amt, date, paidBy) {
        final e = exp ??
            ExpenseItem(
                id: _id(),
                title: '',
                category: '',
                amount: 0,
                date: '',
                monthKey: '');
        e.title = title;
        e.category = cat;
        e.amount = amt;
        e.date = _iso(date);
        e.monthKey = _key(date);
        e.paidBy = paidBy;
        if (exp == null) _expenses.add(e);
        _addLog(
          exp == null ? 'Expense Added: $title' : 'Expense Edited: $title',
          '₹$amt • $cat • Paid by ${_whoLabel(paidBy)} • ${_key(date)}',
          'expense',
        );
        _saveData();
      },
    );
  }

  void _openRoom({RoomModel? room}) {
    openRoomFormDialog(
      context: context,
      room: room,
      defaultFloor: _selectedFloor ?? 'First Floor',
      onMessage: _msg,
      canReduceBeds: (beds) =>
          room == null ||
          !_tenants.any((t) =>
              t.roomId == room.id &&
              !t.isVacated &&
              t.lastMonth.isEmpty &&
              t.bedIndex >= beds),
      onDelete: room == null
          ? null
          : () async {
              if (!await _confirm('Delete ${room.name}?',
                  'Its tenants and their payment history will be removed too.')) {
                return;
              }
              final ids = _tenants
                  .where((t) => t.roomId == room.id)
                  .map((t) => t.id)
                  .toSet();
              _tenants.removeWhere((t) => ids.contains(t.id));
              for (final m in _payments.values) {
                m.removeWhere((k, _) => ids.contains(k));
              }
              _rooms.removeWhere((r) => r.id == room.id);
              _addLog('Room Deleted: ${room.name}', room.floor, 'info');
              _saveData();
            },
      onSave: (name, floor, beds, rent) {
        final r = room ??
            RoomModel(
                id: _id(),
                name: '',
                floor: '',
                totalBeds: 4,
                defaultRent: 4000);
        r.name = name;
        r.floor = floor;
        r.totalBeds = beds;
        r.defaultRent = rent;
        if (room == null) _rooms.add(r);
        _addLog(
          room == null ? 'New Room Created: $name' : 'Room Updated: $name',
          '${r.floor} • $beds beds',
          'info',
        );
        _saveData();
      },
    );
  }

  void _openTenant(RoomModel room, int bed, Tenant? t) {
    openTenantFormDialog(
      context: context,
      room: room,
      bed: bed,
      tenant: t,
      partnerName: _pLabel,
      onMessage: _msg,
      onSave: (name, phone, rent, dueDay, depTotal, depPaid, depBy) {
        final n = t ??
            Tenant(
              id: _id(),
              roomId: room.id,
              bedIndex: bed,
              name: '',
              phone: '',
              monthlyRent: 0,
              dueDay: 5,
              depositAmount: 2000,
              depositPaid: 2000,
              joined: _mKey,
            );
        n.name = name;
        n.phone = phone;
        n.monthlyRent = rent;
        n.dueDay = dueDay;
        n.depositAmount = depTotal;
        n.depositPaid = depPaid;
        final snap = _payments[_mKey]?[n.id];
        if (t != null && snap is Map) snap['rent'] = n.monthlyRent;
        if (t == null) {
          _tenants.add(n);
          if (depBy == 'partner' && n.depositPaid > 0) {
            _recordPartnerTxn(
                kind: 'deposit',
                amount: n.depositPaid,
                monthKey: _mKey,
                tenantId: n.id,
                note: '${n.name} (${room.name})');
          }
        }
        _addLog(
          t == null ? 'New Tenant Joined: ${n.name}' : 'Tenant Edited: ${n.name}',
          t == null
              ? '${room.name} (Bed ${bed + 1})${n.depositPaid > 0 ? ' • Dep ₹${n.depositPaid} (${_whoLabel(depBy)})' : ''}'
              : room.name,
          t == null ? 'deposit' : 'info',
          tenantId: n.id,
        );
        _saveData();
      },
    );
  }

  void _openSettlement(RoomModel room, Tenant t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var initV = t.vacateDate.isNotEmpty
        ? (DateTime.tryParse(t.vacateDate) ?? today)
        : (_key(today) == _mKey
            ? today
            : DateTime(_month.year, _month.month, 15));
    initV = DateTime(initV.year, initV.month, initV.day);

    showDialog(
      context: context,
      builder: (_) => VacateSettlementDialog(
        room: room,
        tenant: t,
        partnerName: _pLabel,
        initialVacateDate: initV,
        getLastDueDate: _lastDueDate,
        computeCalc: _vacateCalcFor,
        onScheduleAutoVacate: (
            {required fromDate,
            required vDate,
            required days,
            required proRent,
            required extra,
            required autoAdjustDep}) {
          final calc = _vacateCalcFor(t, vDate, customFrom: fromDate);
          final vMonth = calc['vMonth'] as String;
          if (calc['beforeDue'] == true) _setRent(t, 0, _key(fromDate));
          final totalCharge = proRent + extra;
          _setRent(t, totalCharge, vMonth);
          t.vacateDate = _iso(vDate);
          t.autoVacate = true;
          t.autoSettleDeposit = autoAdjustDep;
          t.vacateNote =
              'Auto-vacate ${_fmt(_iso(vDate))} (${_fmt(_iso(fromDate))}→${_fmt(_iso(vDate))}, ${days}d) • Rent ₹$totalCharge';
          _addLog('Auto-Vacate Scheduled: ${t.name}',
              '${room.name} • ${t.vacateNote}', 'info',
              tenantId: t.id);
          _saveData();
          _msg('${t.name} will auto-vacate on ${_fmt(_iso(vDate))}.');
        },
        onSettleNow: (
            {required fromDate,
            required vDate,
            required days,
            required proRent,
            required extra,
            required autoAdjustDep,
            required markBalancePaid,
            required collectedBy}) {
          final calc = _vacateCalcFor(t, vDate, customFrom: fromDate);
          final vMonth = calc['vMonth'] as String;
          final prevDue = calc['prevDue'] as int;
          final paidNow = calc['paidNow'] as int;
          if (calc['beforeDue'] == true) _setRent(t, 0, _key(fromDate));
          final totalCharge = proRent + extra;
          _setRent(t, totalCharge, vMonth);

          final remBeforeDep = (prevDue + totalCharge) - paidNow;
          final depUsed = autoAdjustDep ? t.depositPaid : 0;
          final netSettle = depUsed - remBeforeDep;

          var cashCollected = 0;
          if (autoAdjustDep && t.depositPaid > 0) {
            final needed = remBeforeDep.clamp(0, 9999999);
            final fromDep = needed.clamp(0, t.depositPaid);
            final extraCash = needed - fromDep;
            cashCollected = markBalancePaid ? extraCash : 0;
            final paidAdd = fromDep + cashCollected;
            if (paidAdd > 0) _setPaid(t, _paid(t, vMonth) + paidAdd, vMonth);
            t.depositPaid = 0;
          } else if (markBalancePaid && remBeforeDep > 0) {
            cashCollected = remBeforeDep;
            _setPaid(t, _paid(t, vMonth) + cashCollected, vMonth);
          }

          if (cashCollected > 0 && collectedBy == 'partner') {
            _recordPartnerTxn(
                kind: 'rent',
                amount: cashCollected,
                monthKey: vMonth,
                tenantId: t.id,
                note: '${t.name} (${room.name}) Final Settlement');
          }

          final settleLabel = netSettle > 0
              ? 'Refund ₹$netSettle'
              : (netSettle < 0
                  ? (markBalancePaid
                      ? 'Collected ₹${-netSettle} (${_whoLabel(collectedBy)})'
                      : 'Pending Due ₹${-netSettle}')
                  : 'Settled ₹0');
          t.lastMonth = vMonth;
          t.vacateDate = _iso(vDate);
          t.isVacated = true;
          t.autoVacate = false;
          t.vacateNote =
              'Vacated ${_fmt(_iso(vDate))} (${_fmt(_iso(fromDate))}→${_fmt(_iso(vDate))}, ${days}d) • Rent ₹$proRent${extra > 0 ? ' + Extra ₹$extra' : ''} • $settleLabel';
          _addLog('Settled & Vacated: ${t.name}',
              '${room.name} (Bed ${t.bedIndex + 1}) • ${t.vacateNote}', 'deposit',
              tenantId: t.id);
          _saveData();
          _msg('${t.name} vacated & bed is now vacant ($settleLabel).');
        },
      ),
    );
  }

  void _showVacatedSheet(RoomModel room, Tenant t) {
    final totalDue = _totalDue(t);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${t.name} (Vacated)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${room.name} • Bed ${t.bedIndex + 1}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            if (t.vacateNote.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.grey.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8)),
                child: Text(t.vacateNote, style: const TextStyle(fontSize: 12)),
              ),
            const SizedBox(height: 8),
            Text(
              '$_mName Rent: ₹${_rent(t)} • Paid: ₹${_paid(t)}${totalDue > 0 ? ' • Unpaid Due: ₹$totalDue' : ' • Settled ✓'}',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: totalDue > 0 ? _red : _green),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Share.share(
                'EasyRent Vacate Summary\nTenant: ${t.name} (${room.name})\n${t.vacateNote}\nRent: ₹${_rent(t)} | Paid: ₹${_paid(t)}'),
            child: const Text('Share'),
          ),
          TextButton(
            onPressed: () async {
              final bedTaken = _tenants.any((x) =>
                  x.id != t.id &&
                  x.roomId == room.id &&
                  x.bedIndex == t.bedIndex &&
                  x.occupiesBedIn(_mKey));
              if (bedTaken) {
                _msg(
                    'Bed ${t.bedIndex + 1} is already assigned to another tenant.');
                return;
              }
              if (!await _confirm('Undo vacate for ${t.name}?',
                  'Tenant will be restored to Bed ${t.bedIndex + 1}.')) {
                return;
              }
              t.isVacated = false;
              t.lastMonth = '';
              t.vacateDate = '';
              t.autoVacate = false;
              _addLog('Vacate Undone: ${t.name}',
                  '${room.name} (Bed ${t.bedIndex + 1})', 'info',
                  tenantId: t.id);
              _saveData();
              if (mounted) Navigator.pop(ctx);
            },
            child: const Text('Undo Vacate', style: TextStyle(color: _blue)),
          ),
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  void _showBedSheet(RoomModel room, int bed, Tenant? t) {
    if (t == null) {
      _openTenant(room, bed, null);
      return;
    }
    final paid = _paid(t), rent = _rent(t), prevRaw = _prevDueRaw(t);

    showDialog(
      context: context,
      builder: (_) => BedSheetDialog(
        room: room,
        tenant: t,
        monthName: _mName,
        partnerName: _pLabel,
        paid: paid,
        rent: rent,
        prevRaw: prevRaw,
        prevRem: _prevDueRemaining(t),
        curRem: _curRentRemaining(t),
        totalDue: _totalDue(t),
        isOverdue: _overdue(t, _mKey),
        recentLogs: _logs.where((l) => l.tenantId == t.id).take(8).toList(),
        onEditTenant: () => _openTenant(room, bed, t),
        onOpenVacate: () => _openSettlement(room, t),
        onOpenProRata: () {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final lastDue = _lastDueDate(t, today);
          openProRataDialog(
            context: context,
            room: room,
            tenant: t,
            lastDueFormatted: _fmt(_iso(lastDue)),
            initialDays: _daysBetween(lastDue, today),
            onApply: (finalRent, daysTxt, adjustDep) {
              _setRent(t, finalRent);
              if (adjustDep) {
                final deduct = finalRent.clamp(0, t.depositPaid);
                if (deduct > 0) {
                  t.depositPaid -= deduct;
                  _setPaid(t, _paid(t) + deduct);
                }
                _addLog('30-Day Rent Adjusted from Deposit: ₹$deduct',
                    '${t.name} (${room.name}) • ${daysTxt}d • Rent ₹$finalRent • $_mName', 'deposit',
                    tenantId: t.id);
              } else {
                _addLog('30-Day Rent Updated: ₹$finalRent',
                    '${t.name} (${room.name}) • $daysTxt days • $_mName', 'info',
                    tenantId: t.id);
              }
              _saveData();
              _msg('$_mName rent updated to ₹$finalRent');
            },
          );
        },
        onCancelAutoVacate: () {
          t.autoVacate = false;
          t.vacateDate = '';
          _addLog('Auto-Vacate Cancelled: ${t.name}', room.name, 'info',
              tenantId: t.id);
          _saveData();
          _msg('Scheduled auto-vacate cancelled.');
        },
        onAddRent: (add, by) {
          _setPaid(t, (paid + add).clamp(0, 9999999));
          if (by == 'partner') {
            _recordPartnerTxn(
                kind: 'rent',
                amount: add,
                monthKey: _mKey,
                tenantId: t.id,
                note: '${t.name} (${room.name})');
          }
          _addLog('Rent Received: +₹$add',
              '${t.name} (${room.name}) • By ${_whoLabel(by)} • $_mName', 'rent',
              tenantId: t.id);
          _saveData();
        },
        onFullRent: (by) {
          final fullPay = prevRaw + rent;
          final diff = (fullPay - paid).clamp(0, 9999999);
          _setPaid(t, fullPay);
          if (diff > 0 && by == 'partner') {
            _recordPartnerTxn(
                kind: 'rent',
                amount: diff,
                monthKey: _mKey,
                tenantId: t.id,
                note: '${t.name} (${room.name})');
          }
          _addLog('Full Rent Paid: ₹$fullPay',
              '${t.name} (${room.name}) • By ${_whoLabel(by)} • $_mName', 'rent',
              tenantId: t.id);
          _saveData();
        },
        onAddDeposit: (add, by) {
          t.depositPaid = (t.depositPaid + add).clamp(0, 999999);
          if (by == 'partner') {
            _recordPartnerTxn(
                kind: 'deposit',
                amount: add,
                monthKey: _mKey,
                tenantId: t.id,
                note: '${t.name} (${room.name})');
          }
          _addLog('Deposit Received: +₹$add',
              '${t.name} (${room.name}) • By ${_whoLabel(by)}', 'deposit',
              tenantId: t.id);
          _saveData();
        },
        onResetRent: () async {
          if (!await _confirm(
              'Reset rent?', 'Paid amount for $_mName will become ₹0.')) {
            return;
          }
          _setPaid(t, 0);
          _partnerTxns.removeWhere((x) =>
              x['tenantId'] == t.id &&
              x['monthKey'] == _mKey &&
              x['kind'] == 'rent');
          _addLog('Rent Reset to ₹0', '${t.name} (${room.name}) • $_mName',
              'info',
              tenantId: t.id);
          _saveData();
        },
      ),
    );
  }

  void _remind(Tenant t) {
    final prevRem = _prevDueRemaining(t), curRem = _curRentRemaining(t);
    Share.share(prevRem > 0
        ? 'Hi ${t.name}, your rent details for $_mName:\nPrev Balance: ₹$prevRem\nCurrent Rent: ₹$curRem\nTotal Due: ₹${prevRem + curRem}\nPlease pay at the earliest. Thank you.'
        : 'Hi ${t.name}, your rent of ₹$curRem for $_mName was due on ${_fmt(_iso(_due(t, _mKey)))}. Please pay at the earliest. Thank you.');
  }

  String _reportText() {
    final s = _summary(),
        act = _tenants.where((t) => t.activeIn(_mKey)).toList(),
        occCount = _tenants.where((t) => t.occupiesBedIn(_mKey)).length;
    final beds = _rooms.fold(0, (a, r) => a + r.totalBeds),
        maxRent = _rooms.fold(0, (a, r) => a + r.totalBeds * r.defaultRent);
    final b = StringBuffer()
      ..writeln('=== EASYRENT REPORT ($_mName) • $_appVersion ===')
      ..writeln(
          'Occupancy: $occCount/$beds beds (${(beds - occCount).clamp(0, beds)} vacant)')
      ..writeln('Expected: ₹${s.expected} | Max potential: ₹$maxRent');
    if (s.prevDue > 0) b.writeln('Carry Forward (Prev Due): ₹${s.prevDue}');
    b
      ..writeln('Collected: ₹${s.collected}')
      ..writeln(
          'Pending: ₹${s.overdue + s.upcoming} (Overdue ₹${s.overdue} | Not yet due ₹${s.upcoming})')
      ..writeln('Expenses: ₹${s.expenses} | Net Profit: ₹${s.net}')
      ..writeln(
          'Deposits held: ₹${s.depHeld} | Deposit pending: ₹${s.depPending}');

    final pRent = _partnerCollectedInMonth(_mKey, kind: 'rent');
    final pDep = _partnerCollectedInMonth(_mKey, kind: 'deposit');
    final pExp = _partnerExpensesInMonth(_mKey);
    final pHand = _partnerHandoverInMonth(_mKey);
    if (pRent + pDep + pExp + pHand > 0 || _partnerNetOverall() != 0) {
      b.writeln('\n=== PARTNER SUMMARY ($_pLabel) ===');
      b.writeln(
          ' • Collected: ₹${pRent + pDep} (Rent ₹$pRent | Dep ₹$pDep)');
      b.writeln(' • Expenses Paid: ₹$pExp | Handed Over: ₹$pHand');
      b.writeln(
          ' • $_mName Balance: ₹${pRent + pDep - pExp - pHand} | Overall Balance: ₹${_partnerNetOverall()}');
    }

    if (s.overdueList.isNotEmpty) {
      b.writeln('\n=== OVERDUE ===');
      for (final t in s.overdueList) {
        final prevRem = _prevDueRemaining(t), curRem = _curRentRemaining(t);
        b.writeln(prevRem > 0
            ? ' ! ${t.name} (${_roomName(t.roomId)}): Total ₹${prevRem + curRem} • ${_lateText(t)}\n   Prev Due: ₹$prevRem | Current Rent Due: ₹$curRem'
            : ' ! ${t.name} (${_roomName(t.roomId)}): ₹$curRem • ${_lateText(t)}');
      }
    }

    b.writeln('\n=== BY ROOM ===');
    for (final r in _rooms) {
      b.writeln('[${r.name} - ${r.floor}]');
      final rt = act.where((t) => t.roomId == r.id).toList();
      if (rt.isEmpty) b.writeln(' All beds vacant');
      for (final t in rt) {
        final prevRaw = _prevDueRaw(t),
            prevRem = _prevDueRemaining(t),
            curRem = _curRentRemaining(t);
        final vTag = t.isVacated && t.lastMonth == _mKey
            ? ' [Vacated${t.vacateDate.isNotEmpty ? ' ${_fmt(t.vacateDate)}' : ''}]'
            : (t.autoVacate && t.vacateDate.isNotEmpty
                ? ' [Auto-Vacate ${_fmt(t.vacateDate)}]'
                : '');
        b.writeln(
            ' • ${t.name}$vTag: Rent ₹${_rent(t)} | Paid ₹${_paid(t)} | Dep ₹${t.depositPaid}/₹${t.depositAmount}');
        if (prevRaw > 0) {
          b.writeln(
              '   ↳ Prev Balance: ₹$prevRaw (Rem ₹$prevRem) | Cur Bal: ₹$curRem | Total Due: ₹${prevRem + curRem}');
        }
      }
    }

    b.writeln('\n=== EXPENSES BY CATEGORY ===');
    final cat = <String, int>{};
    for (final e in _expenses.where((e) => e.monthKey == _mKey)) {
      cat[e.category] = (cat[e.category] ?? 0) + e.amount;
    }
    if (cat.isEmpty) b.writeln(' No expenses recorded.');
    cat.forEach((k, v) => b.writeln(' • $k: ₹$v'));

    b.writeln('\n=== ${_month.year} (Collected - Expenses = Net) ===');
    for (var m = 1; m <= 12; m++) {
      final y = _summary('${_month.year}-${m.toString().padLeft(2, '0')}');
      if (y.collected + y.expenses > 0) {
        b.writeln(
            ' ${_months[m - 1]}: ₹${y.collected} - ₹${y.expenses} = ₹${y.net}');
      }
    }
    return b.toString();
  }

  Future<void> _shareCsv() async {
    final rows = [
      'Room,Bed,Tenant,Phone,PrevDue,CurrentRent,Paid,PartnerCollected,PrevBal,CurrentBal,TotalDue,Status,VacateDate'
    ];
    for (final t in _tenants.where((t) => t.activeIn(_mKey))) {
      final prevRaw = _prevDueRaw(t),
          r = _rent(t),
          p = _paid(t),
          pCol = _partnerTxns
              .where((x) =>
                  x['tenantId'] == t.id &&
                  x['monthKey'] == _mKey &&
                  x['kind'] == 'rent')
              .fold(0, (a, x) => a + _i(x['amount'], 0)),
          prevRem = _prevDueRemaining(t),
          curRem = _curRentRemaining(t),
          tot = prevRem + curRem,
          status = t.isVacated && t.lastMonth == _mKey
              ? (tot == 0 ? 'Vacated-Settled' : 'Vacated-Due')
              : (tot == 0
                  ? 'Paid'
                  : (_overdue(t, _mKey) ? 'Overdue' : 'Pending'));
      rows.add(
          '${_csv(_roomName(t.roomId))},${t.bedIndex + 1},${_csv(t.name)},${_csv(t.phone)},$prevRaw,$r,$p,$pCol,$prevRem,$curRem,$tot,$status,${_csv(t.vacateDate)}');
    }
    try {
      final f =
          StorageService.writeTempFile('EasyRent_$_mKey.csv', rows.join('\n'));
      await Share.shareXFiles([XFile(f.path)], text: 'EasyRent $_mName');
    } catch (e) {
      _msg('Export failed: $e');
    }
  }

  void _openReport() {
    showDialog(
      context: context,
      builder: (_) => ReportDialog(
        monthName: _mName,
        reportText: _reportText(),
        overdueTenants: _summary().overdueList,
        getTotalDue: _totalDue,
        getSubtitle: (t) => _prevDueRemaining(t) > 0
            ? 'Prev ₹${_prevDueRemaining(t)} + Cur ₹${_curRentRemaining(t)} • ${_lateText(t)}'
            : _lateText(t),
        onRemind: _remind,
        onShareCsv: _shareCsv,
        onMessage: _msg,
      ),
    );
  }

  void _openBackup() {
    showDialog(
      context: context,
      builder: (_) => BackupDialog(
        appVersion: _appVersion,
        partnerName: _pLabel,
        roomCount: _rooms.length,
        tenantCount: _tenants.length,
        expenseCount: _expenses.length,
        lastBackup: _lastBackup,
        onExportFile: () async {
          _lastBackup = _nowStamp();
          _saveData();
          final json = jsonEncode(_backupMap());
          try {
            final f =
                StorageService.writeTempFile('EasyRent_Backup.json', json);
            await Share.shareXFiles([XFile(f.path)],
                text: 'EasyRent Backup ($_lastBackup)');
          } catch (_) {
            Share.share(json);
          }
        },
        onCopyCode: () {
          _lastBackup = _nowStamp();
          _saveData();
          Share.share(jsonEncode(_backupMap()));
          _msg('Backup ready!');
        },
        onRestoreJson: (raw) async {
          if (!await _confirm(
              'Restore backup?', 'This replaces ALL current data.')) {
            return false;
          }
          return _importJson(raw);
        },
      ),
    );
  }

  Widget _list<T>(List<T> items, Widget Function(T) item, String empty) =>
      items.isEmpty
          ? Center(
              child: Text(empty, style: TextStyle(color: Colors.grey.shade600)))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
              itemCount: items.length,
              itemBuilder: (_, i) => item(items[i]),
            );

  Widget _floorCard(String fl) {
    final fr = _rooms.where((r) => r.floor == fl).toList(),
        ids = fr.map((r) => r.id).toSet();
    final occ = _tenants
            .where((t) => t.occupiesBedIn(_mKey) && ids.contains(t.roomId))
            .length,
        beds = fr.fold(0, (a, r) => a + r.totalBeds);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.apartment, color: Colors.blue.shade700),
        ),
        title: Text(fl, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${fr.length} Rooms • $occ/$beds beds occupied'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() {
          _selectedFloor = fl;
          _tab = 'rooms';
        }),
      ),
    );
  }

  Widget _logCard(LogEntry l) {
    final MaterialColor c = {
          'rent': Colors.green,
          'deposit': Colors.teal,
          'expense': Colors.red
        }[l.type] ??
        Colors.blue;
    final ic = {
          'rent': Icons.payments_outlined,
          'deposit': Icons.shield_outlined,
          'expense': Icons.money_off_csred_outlined
        }[l.type] ??
        Icons.history;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: ListTile(
        dense: true,
        isThreeLine: true,
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
              color: c.shade50, borderRadius: BorderRadius.circular(12)),
          child: Icon(ic, color: c.shade700, size: 20),
        ),
        title: Text(l.title,
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 13, color: c.shade700)),
        subtitle: Text('${l.subtitle}\n${l.time}',
            style: const TextStyle(fontSize: 11, height: 1.3)),
      ),
    );
  }

  Widget _tabBar() {
    const tabs = {
      'floors': 'Floors',
      'rooms': 'Rooms',
      'expenses': 'Expenses',
      'history': 'History'
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.grey.shade400),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Row(
            children: [
              for (final e in tabs.entries) ...[
                if (e.key != 'floors')
                  Container(width: 1, color: Colors.grey.shade400),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _tab = e.key;
                      if (e.key == 'rooms') _selectedFloor = null;
                    }),
                    child: Container(
                      color: _tab == e.key
                          ? const Color(0xFFDCE2F9)
                          : Colors.transparent,
                      alignment: Alignment.center,
                      child: Text(
                        e.value,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: _tab == e.key ? const Color(0xFF1E3A8A) : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLocked) {
      return LockScreen(
        expectedPin: _appPin,
        onUnlocked: () => setState(() => _isLocked = false),
        onBiometricTap: _biometricUnlock,
        onMessage: _msg,
      );
    }

    final s = _summary();
    final floors = _rooms.map((r) => r.floor).toSet().toList();
    final rooms = _selectedFloor == null
        ? _rooms
        : _rooms.where((r) => r.floor == _selectedFloor).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Property Management',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            Text('EasyRent $_appVersion',
                style: TextStyle(fontSize: 10, color: Colors.grey)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _darkMode ? 'Light mode' : 'Dark mode',
            onPressed: () {
              setState(() => _darkMode = !_darkMode);
              _saveLock();
              widget.onThemeChanged?.call(_darkMode);
            },
            icon: Icon(_darkMode ? Icons.light_mode : Icons.dark_mode_outlined),
          ),
          IconButton(
            tooltip: 'Partner ($_pLabel)',
            onPressed: _openPartner,
            icon: const Icon(Icons.handshake_outlined, color: _purple),
          ),
          IconButton(
            onPressed: () => openLockSettingsDialog(
              context: context,
              currentPin: _appPin,
              lockEnabled: _lockEnabled,
              onSave: (on, pin) {
                setState(() {
                  _lockEnabled = on;
                  _appPin = pin;
                });
                _saveLock();
                _msg(on ? 'App Lock Enabled!' : 'App Lock Disabled.');
              },
              onLockNow: () => setState(() => _isLocked = true),
              onMessage: _msg,
            ),
            icon: Icon(
              _lockEnabled ? Icons.lock_outline : Icons.lock_open_outlined,
              color: _lockEnabled ? Colors.blue.shade800 : null,
            ),
          ),
          IconButton(
              onPressed: _openReport,
              icon: const Icon(Icons.assessment_outlined),
              tooltip: 'Report'),
          IconButton(
              onPressed: _openBackup,
              icon: const Icon(Icons.cloud_sync_outlined),
              tooltip: 'Backup'),
          IconButton(
              onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1)),
              icon: const Icon(Icons.chevron_left)),
          Center(
              child: Text(_mName,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 11))),
          IconButton(
              onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1)),
              icon: const Icon(Icons.chevron_right)),
        ],
      ),
      body: Column(children: [
        SummaryChips(summary: s),
        _tabBar(),
        Expanded(
          child: _tab == 'floors'
              ? _list(floors, _floorCard, 'No rooms yet.')
              : _tab == 'expenses'
                  ? _list(
                      _expenses.where((e) => e.monthKey == _mKey).toList(),
                      (e) => ExpenseCard(
                        expense: e,
                        formattedDate: _fmt(e.date),
                        partnerName: _pLabel,
                        onEdit: () => _openExpense(exp: e),
                        onDelete: () => _deleteExpense(e),
                      ),
                      'No expenses recorded for $_mName.',
                    )
                  : _tab == 'history'
                      ? _list(
                          _logs.where((l) => l.monthKey == _mKey).toList(),
                          _logCard,
                          'No history logs for $_mName.',
                        )
                      : _list(
                          rooms,
                          (room) => RoomCard(
                            room: room,
                            activeRoomTenants: _tenants
                                .where((t) =>
                                    t.roomId == room.id &&
                                    t.occupiesBedIn(_mKey))
                                .toList(),
                            vacatedRoomTenants: _tenants
                                .where((t) =>
                                    t.roomId == room.id &&
                                    t.isVacated &&
                                    t.lastMonth == _mKey)
                                .toList(),
                            getRent: _rent,
                            getPaid: _paid,
                            getPrevDue: (t) => _prevDueRemaining(t, _mKey),
                            getCurBal: (t) => _curRentRemaining(t, _mKey),
                            isOverdue: (t) => _overdue(t, _mKey),
                            onEditRoom: () => _openRoom(room: room),
                            onTapBed: (bed, t) => _showBedSheet(room, bed, t),
                            onTapVacated: (vt) => _showVacatedSheet(room, vt),
                          ),
                          'No rooms yet. Tap "Add room".',
                        ),
        ),
      ]),
      floatingActionButton: _tab == 'history'
          ? null
          : FloatingActionButton.extended(
              backgroundColor: const Color(0xFFDCE2F9),
              foregroundColor: const Color(0xFF1E3A8A),
              elevation: 2,
              onPressed: () =>
                  _tab == 'expenses' ? _openExpense() : _openRoom(),
              icon: const Icon(Icons.add),
              label: Text(
                _tab == 'expenses' ? 'Add expense' : 'Add room',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
    );
  }
}
