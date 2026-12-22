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

const _ver = 'v1.4.4', _blue = Color(0xFF2563EB), _green = Color(0xFF15803D), _red = Color(0xFFDC2626), _purple = Color(0xFF7C3AED);
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

int _i(dynamic v, int d) => int.tryParse('$v') ?? d;
String _s(dynamic v, [String d = '']) => v == null ? d : '$v';
String _key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
String _iso(DateTime d) => '${_key(d)}-${d.day.toString().padLeft(2, '0')}';
String _fmt(String iso) {
  final p = iso.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
}

class PropertyHome extends StatefulWidget {
  final void Function(bool isDark)? onThemeChanged;
  const PropertyHome({super.key, this.onThemeChanged});
  @override
  State<PropertyHome> createState() => _PropertyHomeState();
}

class _PropertyHomeState extends State<PropertyHome> with WidgetsBindingObserver {
  final _auth = AuthService();
  List<RoomModel> _rooms = [];
  List<Tenant> _tenants = [];
  List<ExpenseItem> _expenses = [];
  List<LogEntry> _logs = [];
  Map _payments = {};
  List _partnerTxns = [];
  String _partnerName = 'Partner', _lastBackup = 'Never', _appPin = '1234', _tab = 'rooms';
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
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if ((s == AppLifecycleState.paused || s == AppLifecycleState.inactive) && _lockEnabled && !_isLocked) {
      setState(() => _isLocked = true);
    } else if (s == AppLifecycleState.resumed) {
      _runAutoVacate(showNotice: true);
    }
  }

  String get _mKey => _key(_month);
  String get _mName => '${_months[_month.month - 1]} ${_month.year}';
  String get _pLabel => _partnerName.trim().isEmpty ? 'Partner' : _partnerName.trim();
  String _who(String by) => by == 'partner' ? _pLabel : 'Me';
  String _id() => '${DateTime.now().microsecondsSinceEpoch}${_seq++}';
  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  String _nowStamp() {
    final n = DateTime.now(), h = n.hour % 12 == 0 ? 12 : n.hour % 12;
    return '${n.day}/${n.month}/${n.year} $h:${n.minute.toString().padLeft(2, '0')} ${n.hour >= 12 ? 'PM' : 'AM'}';
  }

  void _addLog(String title, String sub, String type, {String tenantId = ''}) {
    _logs.insert(0, LogEntry(id: _id(), title: title, subtitle: sub, type: type, time: _nowStamp(), monthKey: _mKey, tenantId: tenantId));
    if (_logs.length > 500) _logs.removeRange(500, _logs.length);
  }

  void _addPTxn(String kind, int amt, String mk, {String tid = '', String note = ''}) {
    if (amt <= 0) return;
    _partnerTxns.insert(0, {'id': _id(), 'kind': kind, 'amount': amt, 'monthKey': mk, 'tenantId': tid, 'note': note, 'time': _nowStamp()});
  }

  int _pCol(String k, [String? kind]) => _partnerTxns
      .where((x) => x['monthKey'] == k && (kind == null ? (x['kind'] == 'rent' || x['kind'] == 'deposit') : x['kind'] == kind))
      .fold<int>(0, (a, x) => a + _i(x['amount'], 0));

  int _pHand(String k) => _partnerTxns
      .where((x) => x['monthKey'] == k && x['kind'] == 'handover')
      .fold<int>(0, (a, x) => a + _i(x['amount'], 0));

  int _pExp(String k) => _expenses
      .where((e) => e.monthKey == k && e.paidBy == 'partner')
      .fold<int>(0, (a, e) => a + e.amount);

  int _pNetAll() => (_partnerTxns
          .where((x) => x['kind'] == 'rent' || x['kind'] == 'deposit')
          .fold<int>(0, (a, x) => a + _i(x['amount'], 0)) -
      _expenses
          .where((e) => e.paidBy == 'partner')
          .fold<int>(0, (a, e) => a + e.amount) -
      _partnerTxns
          .where((x) => x['kind'] == 'handover')
          .fold<int>(0, (a, x) => a + _i(x['amount'], 0))).toInt();

  int _paid(Tenant t, [String? k]) => _i((_payments[k ?? _mKey] as Map?)?[t.id]?['paid'], 0);
  int _rent(Tenant t, [String? k]) => _i((_payments[k ?? _mKey] as Map?)?[t.id]?['rent'], t.monthlyRent);

  void _setPaid(Tenant t, int v, [String? k]) {
    final key = k ?? _mKey;
    final m = (_payments[key] ??= {});
    m[t.id] = {'paid': v, 'rent': _rent(t, key)};
  }

  void _setRent(Tenant t, int v, [String? k]) {
    final key = k ?? _mKey;
    final m = (_payments[key] ??= {});
    m[t.id] = {'paid': _paid(t, key), 'rent': v};
  }

  DateTime _lastDue(Tenant t, DateTime ref) {
    final c = DateTime(ref.year, ref.month, ref.day);
    final d1 = DateTime(c.year, c.month, t.dueDay.clamp(1, DateTime(c.year, c.month + 1, 0).day));
    if (!c.isBefore(d1)) return d1;
    final py = c.month == 1 ? c.year - 1 : c.year, pm = c.month == 1 ? 12 : c.month - 1;
    return DateTime(py, pm, t.dueDay.clamp(1, DateTime(py, pm + 1, 0).day));
  }

  int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays.clamp(0, 99999);

  int _prevDueRaw(Tenant t, [String? k]) {
    final key = k ?? _mKey;
    if (t.joined.length < 7 || t.joined.compareTo(key) >= 0) return 0;
    var y = int.parse(t.joined.substring(0, 4)), m = int.parse(t.joined.substring(5, 7));
    final ey = int.parse(key.substring(0, 4)), em = int.parse(key.substring(5, 7));
    var tr = 0, tp = 0;
    while (y < ey || (y == ey && m < em)) {
      final mk = '$y-${m.toString().padLeft(2, '0')}';
      if (t.activeIn(mk)) {
        tr += _rent(t, mk);
        tp += _paid(t, mk);
      }
      if (++m > 12) {
        m = 1;
        y++;
      }
    }
    return (tr - tp).clamp(0, 9999999).toInt();
  }

  int _prevRem(Tenant t, [String? k]) => (_prevDueRaw(t, k ?? _mKey) - _paid(t, k ?? _mKey)).clamp(0, 9999999).toInt();
  int _curRem(Tenant t, [String? k]) =>
      (_rent(t, k ?? _mKey) - (_paid(t, k ?? _mKey) - _prevDueRaw(t, k ?? _mKey)).clamp(0, 9999999)).clamp(0, 9999999).toInt();
  int _totalDue(Tenant t, [String? k]) => _prevRem(t, k) + _curRem(t, k);

  DateTime _due(Tenant t, String k) {
    final y = int.parse(k.substring(0, 4)), m = int.parse(k.substring(5));
    return DateTime(y, m, t.dueDay.clamp(1, DateTime(y, m + 1, 0).day));
  }

  bool _overdue(Tenant t, String k) => _prevRem(t, k) > 0 || (_curRem(t, k) > 0 && !DateTime.now().isBefore(_due(t, k)));
  String _roomName(String id) => _rooms.where((r) => r.id == id).map((r) => r.name).join();

  Map<String, dynamic> _vacateCalc(Tenant t, DateTime vDate, {DateTime? customFrom}) {
    final cv = DateTime(vDate.year, vDate.month, vDate.day);
    final from = customFrom ?? _lastDue(t, cv);
    final vm = _key(cv), beforeDue = cv.isBefore(_due(t, vm));
    final days = _daysBetween(from, cv);
    return {
      'fromDate': from,
      'vDate': cv,
      'vMonth': vm,
      'beforeDue': beforeDue,
      'days': days,
      'proRent': ((t.monthlyRent / 30.0) * days).round(),
      'prevDue': _prevDueRaw(t, beforeDue ? _key(from) : vm),
      'paidNow': _paid(t, vm) + (beforeDue ? _paid(t, _key(from)) : 0),
    };
  }

  void _runAutoVacate({bool showNotice = false}) {
    final today = _iso(DateTime.now());
    var count = 0;
    for (final t in _tenants) {
      if (t.autoVacate && !t.isVacated && t.vacateDate.isNotEmpty && today.compareTo(t.vacateDate) >= 0) {
        final vd = DateTime.tryParse(t.vacateDate) ?? DateTime.now();
        final c = _vacateCalc(t, vd);
        final vm = c['vMonth'] as String, from = c['fromDate'] as DateTime;
        if (c['beforeDue'] == true) _setRent(t, 0, _key(from));
        if (t.autoSettleDeposit && t.depositPaid > 0) {
          final req = (c['prevDue'] as int) + _rent(t, vm);
          final adj = (req - (c['paidNow'] as int)).clamp(0, t.depositPaid).toInt();
          if (adj > 0) _setPaid(t, _paid(t, vm) + adj, vm);
          t.depositPaid = 0;
        }
        t.lastMonth = vm;
        t.isVacated = true;
        t.autoVacate = false;
        t.vacateNote = 'Auto-vacated ${_fmt(t.vacateDate)} (${c['days']}d)';
        _addLog('Auto-Vacated: ${t.name}', '${_roomName(t.roomId)} • ${t.vacateNote}', 'info', tenantId: t.id);
        count++;
      }
    }
    if (count > 0) {
      _saveData();
      if (showNotice) _msg('$count tenant(s) auto-vacated today.');
    }
  }

  MonthSummary _summary([String? k]) {
    final key = k ?? _mKey, s = MonthSummary();
    for (final t in _tenants.where((t) => t.activeIn(key))) {
      s.expected += _rent(t, key);
      s.prevDue += _prevDueRaw(t, key);
      s.collected += _paid(t, key);
      s.depHeld += t.depositPaid;
      if (t.occupiesBedIn(key)) s.depPending += (t.depositAmount - t.depositPaid).clamp(0, t.depositAmount).toInt();
      final pr = _prevRem(t, key), cr = _curRem(t, key), co = cr > 0 && !DateTime.now().isBefore(_due(t, key));
      s.overdue += pr + (co ? cr : 0);
      if (!co) s.upcoming += cr;
      if (pr > 0 || co) s.overdueList.add(t);
    }
    s.expenses = _expenses.where((e) => e.monthKey == key).fold<int>(0, (a, e) => a + e.amount);
    return s;
  }

  Map<String, dynamic> _backupMap() => {
        'app': 'EasyRent_Tracker',
        'version': 6,
        'appVersion': _ver,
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
    await StorageService.saveRawData(jsonEncode(_backupMap()));
  }

  Future<void> _loadData() async {
    final st = await StorageService.loadSettings();
    _appPin = _s(st['pin'], '1234');
    _lockEnabled = st['lock'] == true;
    _darkMode = st['dark'] == true;
    final raw = await StorageService.loadRawData();
    if (raw != null) _importJson(raw, silent: true, save: false);
    _runAutoVacate();
    if (mounted) setState(() => _isLocked = _lockEnabled);
    if (_lockEnabled && await _auth.authenticate() && mounted) setState(() => _isLocked = false);
  }

  bool _importJson(String raw, {bool silent = false, bool save = true}) {
    try {
      final d = jsonDecode(raw) as Map;
      _rooms = (d['rooms'] as List? ?? []).map((e) => RoomModel.fromJson(Map<String, dynamic>.from(e))).toList();
      _tenants = (d['tenants'] as List? ?? []).map((e) => Tenant.fromJson(Map<String, dynamic>.from(e))).toList();
      _expenses = (d['expenses'] as List? ?? []).map((e) => ExpenseItem.fromJson(Map<String, dynamic>.from(e))).toList();
      _logs = (d['logs'] as List? ?? []).map((e) => LogEntry.fromJson(Map<String, dynamic>.from(e))).toList();
      _payments = Map.from(d['payments'] as Map? ?? {});
      _partnerTxns = List.from(d['partnerTxns'] as List? ?? []);
      if (d['partnerName'] != null) _partnerName = '${d['partnerName']}';
      if (d['lastBackupTime'] != null) _lastBackup = '${d['lastBackupTime']}';
      if (save) _saveData();
      if (!silent) _msg('Backup restored!');
      return true;
    } catch (_) {
      if (!silent) _msg('Invalid backup!');
      return false;
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(title: Text(title), content: Text(body), actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes')),
        ]),
      ) ??
      false;

  String _reportText() {
    final s = _summary();
    final totalBeds = _rooms.fold<int>(0, (a, r) => a + r.totalBeds);
    final occBeds = _tenants.where((t) => t.occupiesBedIn(_mKey)).length;
    final vacantBeds = (totalBeds - occBeds).clamp(0, totalBeds).toInt();
    final occPct = totalBeds > 0 ? ((occBeds / totalBeds) * 100).round() : 0;
    final maxRent = _rooms.fold<int>(0, (a, r) => a + (r.totalBeds * r.defaultRent));

    final b = StringBuffer()
      ..writeln('=== EASYRENT REPORT ($_mName) • $_ver ===')
      ..writeln('\n=== OCCUPANCY ===')
      ..writeln('Rooms: ${_rooms.length} | Beds: $occBeds/$totalBeds ($occPct% Full)')
      ..writeln('Vacant Beds: $vacantBeds | Max Potential: ₹$maxRent')
      ..writeln('\n=== FINANCE ===')
      ..writeln('Expected: ₹${s.expected} | Collected: ₹${s.collected} | Pending: ₹${s.overdue + s.upcoming}')
      ..writeln('Expenses: ₹${s.expenses} | Net Profit: ₹${s.net} | Deposits: ₹${s.depHeld}')
      ..writeln('\n=== BY ROOM ===');

    for (final r in _rooms) {
      final roomOcc = _tenants.where((t) => t.occupiesBedIn(_mKey) && t.roomId == r.id).length;
      final roomVac = (r.totalBeds - roomOcc).clamp(0, r.totalBeds).toInt();
      b.writeln('[${r.name}] • $roomOcc/${r.totalBeds} Occupied • $roomVac Vacant');
      final roomTenants = _tenants.where((t) => t.activeIn(_mKey) && t.roomId == r.id);
      if (roomTenants.isEmpty) {
        b.writeln(' • All beds vacant');
      } else {
        for (final t in roomTenants) {
          final vTag = t.isVacated && t.lastMonth == _mKey
              ? ' [Vacated${t.vacateDate.isNotEmpty ? ' ${_fmt(t.vacateDate)}' : ''}]'
              : '';
          b.writeln(' • ${t.name}$vTag: Rent ₹${_rent(t)} | Paid ₹${_paid(t)} | Bal ₹${_totalDue(t)}');
        }
      }
    }
    return b.toString();
  }

  void _openBreakdown(String metric, MonthSummary s) {
    const amber = Color(0xFFD97706);
    final active = _tenants.where((t) => t.activeIn(_mKey)).toList();
    SummaryBreakdownData data;

    switch (metric) {
      case 'occupancy':
        final totalBeds = _rooms.fold<int>(0, (a, r) => a + r.totalBeds);
        final occBeds = _tenants.where((t) => t.occupiesBedIn(_mKey)).length;
        final vacBeds = (totalBeds - occBeds).clamp(0, totalBeds).toInt();
        final pct = totalBeds > 0 ? ((occBeds / totalBeds) * 100).round() : 0;
        final maxRent = _rooms.fold<int>(0, (a, r) => a + (r.totalBeds * r.defaultRent));
        final occItems = <BreakdownLine>[];
        for (final r in _rooms) {
          final ro = _tenants.where((t) => t.occupiesBedIn(_mKey) && t.roomId == r.id).length;
          final rv = (r.totalBeds - ro).clamp(0, r.totalBeds).toInt();
          occItems.add(BreakdownLine(
            r.name,
            0,
            subtitle: '${r.floor} • Vacant: $rv',
            valueText: '$ro/${r.totalBeds} Full',
            color: rv == 0 ? _green : _blue,
          ));
        }
        data = SummaryBreakdownData(
          title: 'Occupancy ($_mName)',
          formula: 'Occupancy % = (Occupied Beds ÷ Total Beds) × 100',
          total: occBeds,
          totalText: '$occBeds/$totalBeds ($pct%)',
          color: _blue,
          splitLines: [
            BreakdownLine('Total Rooms', 0, valueText: '${_rooms.length}'),
            BreakdownLine('Occupied Beds', 0, valueText: '$occBeds', color: _green),
            BreakdownLine('Vacant Beds', 0, valueText: '$vacBeds', color: amber),
            BreakdownLine('Max Rent Potential', maxRent, color: _blue),
          ],
          items: occItems,
          note: 'ഈ മാസം Vacate ആയവരെ Occupied Beds-ൽ ഉൾപ്പെടുത്തിയിട്ടില്ല.',
        );
        break;

      case 'expected':
        data = SummaryBreakdownData(
          title: 'Expected Rent ($_mName)',
          formula: 'Expected = ഈ മാസം Active ആയ എല്ലാ വാടകക്കാരുടെയും വാടകയുടെ ആകെ തുക (Prev Due ഒഴികെ)',
          total: s.expected,
          color: _blue,
          splitLines: [
            BreakdownLine('Current Month Expected', s.expected, color: _blue),
            if (s.prevDue > 0) BreakdownLine('Prev Due (Carry Forward)', s.prevDue, color: amber),
            if (s.prevDue > 0) BreakdownLine('Total Receivable', s.expected + s.prevDue, color: _blue, isTotal: true),
          ],
          items: [
            for (final t in active)
              BreakdownLine(
                t.name,
                _rent(t),
                subtitle: '${_roomName(t.roomId)} • Bed ${t.bedIndex + 1}${t.isVacated && t.lastMonth == _mKey ? ' • [Vacated]' : ''}',
                color: _blue,
              ),
          ],
        );
        break;

      case 'prevDue':
        var totClr = 0;
        var totRem = 0;
        final items = <BreakdownLine>[];
        for (final t in active) {
          final raw = _prevDueRaw(t, _mKey);
          if (raw <= 0) continue;
          final rem = _prevRem(t, _mKey);
          final clr = raw - rem;
          totClr += clr;
          totRem += rem;
          items.add(BreakdownLine(
            t.name,
            raw,
            subtitle: '${_roomName(t.roomId)} • Cleared: ₹$clr • Remaining: ₹$rem',
            color: rem > 0 ? _red : _green,
          ));
        }
        data = SummaryBreakdownData(
          title: 'Prev Due Carry Forward',
          formula: 'Prev Due = ചേർന്ന മാസം മുതൽ കഴിഞ്ഞ മാസം വരെയുള്ള (ആകെ Rent − ആകെ Paid)',
          total: s.prevDue,
          color: amber,
          splitLines: [
            BreakdownLine('Cleared This Month', totClr, color: _green),
            BreakdownLine('Still Remaining', totRem, color: _red),
            BreakdownLine('Total Carry Forward', s.prevDue, color: amber, isTotal: true),
          ],
          items: items,
        );
        break;

      case 'collected':
        final pRent = _pCol(_mKey, 'rent');
        final meRent = s.collected - pRent;
        final colItems = <BreakdownLine>[];
        for (final t in active) {
          final p = _paid(t);
          if (p <= 0) continue;
          final tp = _partnerTxns
              .where((x) => x['tenantId'] == t.id && x['monthKey'] == _mKey && x['kind'] == 'rent')
              .fold<int>(0, (a, x) => a + _i(x['amount'], 0));
          final whoTxt = tp > 0
              ? (tp >= p ? '$_pLabel: ₹$tp' : '$_pLabel: ₹$tp, Me: ₹${p - tp}')
              : 'Me: ₹$p';
          colItems.add(BreakdownLine(
            t.name,
            p,
            subtitle: '${_roomName(t.roomId)} • $whoTxt${t.isVacated && t.lastMonth == _mKey ? ' • [Vacated]' : ''}',
            color: _green,
          ));
        }
        data = SummaryBreakdownData(
          title: 'Collected Rent ($_mName)',
          formula: 'Collected = ഈ മാസം രേഖപ്പെടുത്തിയ ആകെ വാടക പേയ്‌മെന്റുകൾ',
          total: s.collected,
          color: _green,
          splitLines: [
            BreakdownLine('Collected by Me', meRent, color: _blue),
            if (pRent > 0) BreakdownLine('Collected by $_pLabel', pRent, color: _purple),
            BreakdownLine('Total Collected', s.collected, color: _green, isTotal: true),
          ],
          items: colItems,
        );
        break;

      case 'overdue':
        var prevSum = 0;
        var curOdSum = 0;
        final items = <BreakdownLine>[];
        for (final t in active) {
          final pr = _prevRem(t, _mKey);
          final cr = _curRem(t, _mKey);
          final co = cr > 0 && !DateTime.now().isBefore(_due(t, _mKey));
          final amt = pr + (co ? cr : 0);
          if (amt <= 0) continue;
          prevSum += pr;
          if (co) curOdSum += cr;
          final parts = <String>[_roomName(t.roomId)];
          if (pr > 0) parts.add('Prev ₹$pr');
          if (co) parts.add('Cur ₹$cr (Due ${_fmt(_iso(_due(t, _mKey)))})');
          items.add(BreakdownLine(t.name, amt, subtitle: parts.join(' • '), color: _red));
        }
        data = SummaryBreakdownData(
          title: 'Overdue ($_mName)',
          formula: 'Overdue = Prev Due Remaining + Due Date കഴിഞ്ഞ ഈ മാസത്തെ ബാക്കി വാടക',
          total: s.overdue,
          color: _red,
          splitLines: [
            BreakdownLine('Prev Due Remaining', prevSum, color: amber),
            BreakdownLine('Current Rent Overdue', curOdSum, color: _red),
            BreakdownLine('Total Overdue', s.overdue, color: _red, isTotal: true),
          ],
          items: items,
        );
        break;

      case 'upcoming':
        final items = <BreakdownLine>[];
        for (final t in active) {
          final cr = _curRem(t, _mKey);
          final co = cr > 0 && !DateTime.now().isBefore(_due(t, _mKey));
          if (!co && cr > 0) {
            items.add(BreakdownLine(
              t.name,
              cr,
              subtitle: '${_roomName(t.roomId)} • Due ${_fmt(_iso(_due(t, _mKey)))} • Rent ₹${_rent(t)}',
              color: amber,
            ));
          }
        }
        data = SummaryBreakdownData(
          title: 'Not Yet Due ($_mName)',
          formula: 'Not Yet Due = Due Date എത്താത്ത ഈ മാസത്തെ ബാക്കി വാടക',
          total: s.upcoming,
          color: amber,
          items: items,
        );
        break;

      case 'expenses':
        final mExp = _expenses.where((e) => e.monthKey == _mKey).toList();
        final pExp = _pExp(_mKey);
        final meExp = s.expenses - pExp;
        final catMap = <String, int>{};
        for (final e in mExp) {
          catMap[e.category] = (catMap[e.category] ?? 0) + e.amount;
        }
        data = SummaryBreakdownData(
          title: 'Expenses ($_mName)',
          formula: 'Expenses = ഈ മാസത്തെ എല്ലാ ചെലവ് എൻട്രികളുടെയും ആകെ തുക',
          total: s.expenses,
          color: _red,
          splitLines: [
            BreakdownLine('Paid by Me', meExp, color: _blue),
            if (pExp > 0) BreakdownLine('Paid by $_pLabel', pExp, color: _purple),
            for (final c in catMap.entries) BreakdownLine('Category: ${c.key}', c.value),
            BreakdownLine('Total Expenses', s.expenses, color: _red, isTotal: true),
          ],
          items: [
            for (final e in mExp)
              BreakdownLine(
                e.title,
                e.amount,
                subtitle: '${e.category} • ${_fmt(e.date)} • By ${_who(e.paidBy)}',
                color: _red,
              ),
          ],
        );
        break;

      case 'net':
        final catMap = <String, int>{};
        for (final e in _expenses.where((e) => e.monthKey == _mKey)) {
          catMap[e.category] = (catMap[e.category] ?? 0) + e.amount;
        }
        data = SummaryBreakdownData(
          title: 'Net Profit ($_mName)',
          formula: 'Net Profit = Collected Rent − Expenses',
          total: s.net,
          color: s.net >= 0 ? _green : _red,
          splitLines: [
            BreakdownLine('Collected Rent', s.collected, color: _green),
            BreakdownLine('Total Expenses', s.expenses, color: _red, isNegative: true),
            BreakdownLine('Net Profit', s.net, color: s.net >= 0 ? _green : _red, isTotal: true),
          ],
          items: [
            BreakdownLine('Rent Collected', s.collected, color: _green),
            for (final c in catMap.entries)
              BreakdownLine('Expense: ${c.key}', c.value, color: _red, isNegative: true),
          ],
          note: 'Security Deposit (₹${s.depHeld}) തിരിച്ചുകൊടുക്കേണ്ട തുകയായതിനാൽ Net Profit-ൽ കൂട്ടിയിട്ടില്ല.',
        );
        break;

      case 'depHeld':
        data = SummaryBreakdownData(
          title: 'Security Deposits Held',
          formula: 'Deposits Held = ഈ മാസം Active ആയ വാടകക്കാരിൽ നിന്ന് കയ്യിലുള്ള ആകെ Deposit',
          total: s.depHeld,
          color: Colors.teal,
          items: [
            for (final t in active)
              if (t.depositPaid > 0)
                BreakdownLine(
                  t.name,
                  t.depositPaid,
                  subtitle: '${_roomName(t.roomId)} • Agreed ₹${t.depositAmount}',
                  color: Colors.teal,
                ),
          ],
        );
        break;

      case 'depPending':
        final items = <BreakdownLine>[];
        for (final t in _tenants.where((t) => t.occupiesBedIn(_mKey))) {
          final pend = (t.depositAmount - t.depositPaid).clamp(0, t.depositAmount).toInt();
          if (pend > 0) {
            items.add(BreakdownLine(
              t.name,
              pend,
              subtitle: '${_roomName(t.roomId)} • Agreed ₹${t.depositAmount} − Paid ₹${t.depositPaid}',
              color: amber,
            ));
          }
        }
        data = SummaryBreakdownData(
          title: 'Deposit Pending',
          formula: 'Deposit Pending = നിലവിൽ ബെഡിലുള്ളവരുടെ (Agreed Deposit − Paid Deposit)',
          total: s.depPending,
          color: amber,
          items: items,
        );
        break;

      default:
        return;
    }

    showSummaryBreakdown(context, data);
  }

  void _onMenuAction(String action, MonthSummary s) {
    switch (action) {
      case 'partner':
        showDialog(
          context: context,
          builder: (_) => PartnerDialog(
            partnerName: _pLabel,
            monthName: _mName,
            monthRent: _pCol(_mKey, 'rent'),
            monthDeposit: _pCol(_mKey, 'deposit'),
            monthExpense: _pExp(_mKey),
            monthHandover: _pHand(_mKey),
            overallNet: _pNetAll(),
            recentTxns: _partnerTxns.take(6).toList(),
            onSaveName: (nm) {
              _partnerName = nm;
              _saveData();
            },
            onRecordHandover: (amt, note) {
              _addPTxn('handover', amt, _mKey, note: note);
              _addLog('Partner Handover: ₹$amt', 'From $_pLabel • $_mName', 'rent');
              _saveData();
            },
            onMessage: _msg,
          ),
        );
        break;
      case 'report':
        showDialog(
          context: context,
          builder: (_) => ReportDialog(
            monthName: _mName,
            reportText: _reportText(),
            overdueTenants: s.overdueList,
            getTotalDue: _totalDue,
            getSubtitle: (t) => 'Due: ₹${_totalDue(t)}',
            onRemind: (t) => Share.share('Hi ${t.name}, your rent due for $_mName is ₹${_totalDue(t)}. Please pay soon.'),
            onShareCsv: () => Share.share(_reportText()),
            onMessage: _msg,
          ),
        );
        break;
      case 'backup':
        showDialog(
          context: context,
          builder: (_) => BackupDialog(
            appVersion: _ver,
            partnerName: _pLabel,
            roomCount: _rooms.length,
            tenantCount: _tenants.length,
            expenseCount: _expenses.length,
            lastBackup: _lastBackup,
            onExportFile: () async {
              _lastBackup = _nowStamp();
              _saveData();
              final f = StorageService.writeTempFile('EasyRent_Backup.json', jsonEncode(_backupMap()));
              await Share.shareXFiles([XFile(f.path)]);
            },
            onCopyCode: () {
              _lastBackup = _nowStamp();
              _saveData();
              Share.share(jsonEncode(_backupMap()));
            },
            onRestoreJson: (raw) async => await _confirm('Restore?', 'Replace all data?') && _importJson(raw),
          ),
        );
        break;
      case 'lock':
        openLockSettingsDialog(
          context: context,
          currentPin: _appPin,
          lockEnabled: _lockEnabled,
          onSave: (on, pin) {
            setState(() {
              _lockEnabled = on;
              _appPin = pin;
            });
            StorageService.saveSettings(pin: pin, lock: on, dark: _darkMode);
          },
          onLockNow: () => setState(() => _isLocked = true),
          onMessage: _msg,
        );
        break;
      case 'theme':
        setState(() => _darkMode = !_darkMode);
        StorageService.saveSettings(pin: _appPin, lock: _lockEnabled, dark: _darkMode);
        widget.onThemeChanged?.call(_darkMode);
        break;
    }
  }

  Widget _tabBar() {
    const tabs = {'floors': 'Floors', 'rooms': 'Rooms', 'expenses': 'Expenses', 'history': 'History'};
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Container(
        height: 40,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.grey.shade400)),
        child: Row(children: [
          for (final e in tabs.entries)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() {
                  _tab = e.key;
                  if (e.key == 'rooms') _selectedFloor = null;
                }),
                child: Container(
                  color: _tab == e.key ? const Color(0xFFDCE2F9) : Colors.transparent,
                  alignment: Alignment.center,
                  child: Text(e.value,
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: _tab == e.key ? const Color(0xFF1E3A8A) : null)),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLocked) {
      return LockScreen(
        expectedPin: _appPin,
        onUnlocked: () => setState(() => _isLocked = false),
        onBiometricTap: () async {
          if (await _auth.authenticate() && mounted) setState(() => _isLocked = false);
        },
        onMessage: _msg,
      );
    }

    final s = _summary();
    final floors = _rooms.map((r) => r.floor).toSet().toList();
    final rooms = _selectedFloor == null ? _rooms : _rooms.where((r) => r.floor == _selectedFloor).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('EasyRent', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            Text(_ver, style: TextStyle(fontSize: 10, color: Colors.grey)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Center(child: Text(_mName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
          IconButton(
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            icon: const Icon(Icons.chevron_right),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) => _onMenuAction(v, s),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'partner',
                child: Row(children: [
                  const Icon(Icons.handshake_outlined, color: _purple, size: 20),
                  const SizedBox(width: 10),
                  Text('Partner ($_pLabel)'),
                ]),
              ),
              const PopupMenuItem(
                value: 'report',
                child: Row(children: [
                  Icon(Icons.assessment_outlined, color: _blue, size: 20),
                  SizedBox(width: 10),
                  Text('Monthly Report'),
                ]),
              ),
              const PopupMenuItem(
                value: 'backup',
                child: Row(children: [
                  Icon(Icons.cloud_sync_outlined, color: _green, size: 20),
                  SizedBox(width: 10),
                  Text('Backup & Restore'),
                ]),
              ),
              PopupMenuItem(
                value: 'lock',
                child: Row(children: [
                  Icon(_lockEnabled ? Icons.lock_outline : Icons.lock_open_outlined, size: 20),
                  const SizedBox(width: 10),
                  Text(_lockEnabled ? 'App Lock (On)' : 'App Lock (Off)'),
                ]),
              ),
              PopupMenuItem(
                value: 'theme',
                child: Row(children: [
                  Icon(_darkMode ? Icons.light_mode : Icons.dark_mode_outlined, size: 20),
                  const SizedBox(width: 10),
                  Text(_darkMode ? 'Light Mode' : 'Dark Mode'),
                ]),
              ),
            ],
          ),
        ],
      ),
      body: Column(children: [
        SummaryChips(
          summary: s,
          occupiedBeds: _tenants.where((t) => t.occupiesBedIn(_mKey)).length,
          totalBeds: _rooms.fold<int>(0, (a, r) => a + r.totalBeds),
          onTapChip: (metric) => _openBreakdown(metric, s),
        ),
        _tabBar(),
        Expanded(
          child: _tab == 'floors'
              ? ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: floors.length,
                  itemBuilder: (_, i) => Card(
                    child: ListTile(
                      title: Text(floors[i], style: const TextStyle(fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(() {
                        _selectedFloor = floors[i];
                        _tab = 'rooms';
                      }),
                    ),
                  ),
                )
              : _tab == 'expenses'
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
                      children: [
                        for (final e in _expenses.where((e) => e.monthKey == _mKey))
                          ExpenseCard(
                            expense: e,
                            formattedDate: _fmt(e.date),
                            partnerName: _pLabel,
                            onEdit: () => _openExpense(e),
                            onDelete: () async {
                              if (await _confirm('Delete?', e.title)) {
                                _expenses.remove(e);
                                _saveData();
                              }
                            },
                          ),
                      ],
                    )
                  : _tab == 'history'
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
                          children: [
                            for (final l in _logs.where((l) => l.monthKey == _mKey))
                              Card(child: ListTile(dense: true, title: Text(l.title), subtitle: Text('${l.subtitle}\n${l.time}'))),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
                          children: [
                            for (final room in rooms)
                              RoomCard(
                                room: room,
                                activeRoomTenants: _tenants.where((t) => t.roomId == room.id && t.occupiesBedIn(_mKey)).toList(),
                                vacatedRoomTenants: _tenants.where((t) => t.roomId == room.id && t.isVacated && t.lastMonth == _mKey).toList(),
                                getRent: _rent,
                                getPaid: _paid,
                                getPrevDue: (t) => _prevRem(t, _mKey),
                                getCurBal: (t) => _curRem(t, _mKey),
                                isOverdue: (t) => _overdue(t, _mKey),
                                onEditRoom: () => _openRoom(room),
                                onTapBed: (bed, t) => _openBed(room, bed, t),
                                onTapVacated: (vt) => _showVacatedSheet(room, vt),
                              ),
                          ],
                        ),
        ),
      ]),
      floatingActionButton: _tab == 'history'
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _tab == 'expenses' ? _openExpense(null) : _openRoom(null),
              icon: const Icon(Icons.add),
              label: Text(_tab == 'expenses' ? 'Add expense' : 'Add room'),
            ),
    );
  }

  void _openExpense(ExpenseItem? exp) => openExpenseFormDialog(
        context: context,
        exp: exp,
        defaultDate: DateTime.now(),
        partnerName: _pLabel,
        onMessage: _msg,
        onDelete: exp == null
            ? null
            : () {
                _expenses.remove(exp);
                _saveData();
              },
        onSave: (title, cat, amt, date, paidBy) {
          final e = exp ?? ExpenseItem(id: _id(), title: '', category: '', amount: 0, date: '', monthKey: '');
          e
            ..title = title
            ..category = cat
            ..amount = amt
            ..date = _iso(date)
            ..monthKey = _key(date)
            ..paidBy = paidBy;
          if (exp == null) _expenses.add(e);
          _addLog('Expense: $title', '₹$amt • By ${_who(paidBy)}', 'expense');
          _saveData();
        },
      );

  void _openRoom(RoomModel? room) => openRoomFormDialog(
        context: context,
        room: room,
        defaultFloor: _selectedFloor ?? 'First Floor',
        onMessage: _msg,
        canReduceBeds: (b) => room == null || !_tenants.any((t) => t.roomId == room.id && !t.isVacated && t.bedIndex >= b),
        onDelete: room == null
            ? null
            : () {
                _rooms.remove(room);
                _tenants.removeWhere((t) => t.roomId == room.id);
                _saveData();
              },
        onSave: (name, floor, beds, rent) {
          final r = room ?? RoomModel(id: _id(), name: '', floor: '', totalBeds: 4, defaultRent: 4000);
          r
            ..name = name
            ..floor = floor
            ..totalBeds = beds
            ..defaultRent = rent;
          if (room == null) _rooms.add(r);
          _saveData();
        },
      );

  void _openBed(RoomModel room, int bed, Tenant? t) {
    if (t == null) {
      openTenantFormDialog(
        context: context,
        room: room,
        bed: bed,
        partnerName: _pLabel,
        onMessage: _msg,
        onSave: (name, phone, rent, due, depT, depP, by) {
          final n = Tenant(
              id: _id(),
              roomId: room.id,
              bedIndex: bed,
              name: name,
              phone: phone,
              monthlyRent: rent,
              dueDay: due,
              depositAmount: depT,
              depositPaid: depP,
              joined: _mKey);
          _tenants.add(n);
          if (by == 'partner' && depP > 0) _addPTxn('deposit', depP, _mKey, tid: n.id, note: name);
          _addLog('Joined: $name', '${room.name} • Dep ₹$depP (${_who(by)})', 'deposit', tenantId: n.id);
          _saveData();
        },
      );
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
        prevRem: _prevRem(t),
        curRem: _curRem(t),
        totalDue: _totalDue(t),
        isOverdue: _overdue(t, _mKey),
        recentLogs: _logs.where((l) => l.tenantId == t.id).take(6).toList(),
        onEditTenant: () => openTenantFormDialog(
          context: context,
          room: room,
          bed: bed,
          tenant: t,
          partnerName: _pLabel,
          onMessage: _msg,
          onSave: (name, phone, r, due, depT, depP, _) {
            t
              ..name = name
              ..phone = phone
              ..monthlyRent = r
              ..dueDay = due
              ..depositAmount = depT
              ..depositPaid = depP;
            _saveData();
          },
        ),
        onOpenVacate: () => showDialog(
          context: context,
          builder: (_) => VacateSettlementDialog(
            room: room,
            tenant: t,
            partnerName: _pLabel,
            initialVacateDate: DateTime.now(),
            getLastDueDate: _lastDue,
            computeCalc: _vacateCalc,
            onScheduleAutoVacate: (
                {required fromDate, required vDate, required days, required proRent, required extra, required autoAdjustDep}) {
              final c = _vacateCalc(t, vDate, customFrom: fromDate), vm = c['vMonth'] as String;
              if (c['beforeDue'] == true) _setRent(t, 0, _key(fromDate));
              _setRent(t, proRent + extra, vm);
              t
                ..vacateDate = _iso(vDate)
                ..autoVacate = true
                ..autoSettleDeposit = autoAdjustDep;
              _saveData();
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
              final c = _vacateCalc(t, vDate, customFrom: fromDate), vm = c['vMonth'] as String;
              if (c['beforeDue'] == true) _setRent(t, 0, _key(fromDate));
              final charge = proRent + extra;
              _setRent(t, charge, vm);
              final rem = ((c['prevDue'] as int) + charge) - (c['paidNow'] as int);
              final depUsed = autoAdjustDep ? t.depositPaid : 0;
              final cash = markBalancePaid ? (rem - depUsed).clamp(0, 9999999).toInt() : 0;
              if (depUsed + cash > 0) _setPaid(t, _paid(t, vm) + depUsed + cash, vm);
              if (autoAdjustDep) t.depositPaid = 0;
              if (cash > 0 && collectedBy == 'partner') _addPTxn('rent', cash, vm, tid: t.id, note: t.name);
              t
                ..lastMonth = vm
                ..vacateDate = _iso(vDate)
                ..isVacated = true
                ..autoVacate = false
                ..vacateNote = 'Vacated ${_fmt(_iso(vDate))} (${days}d)';
              _addLog('Vacated: ${t.name}', '${room.name} • ${t.vacateNote}', 'deposit', tenantId: t.id);
              _saveData();
            },
          ),
        ),
        onOpenProRata: () {
          final ld = _lastDue(t, DateTime.now());
          openProRataDialog(
            context: context,
            room: room,
            tenant: t,
            lastDueFormatted: _fmt(_iso(ld)),
            initialDays: _daysBetween(ld, DateTime.now()),
            onApply: (r, d, adj) {
              _setRent(t, r);
              if (adj) {
                final ded = r.clamp(0, t.depositPaid).toInt();
                t.depositPaid -= ded;
                _setPaid(t, _paid(t) + ded);
              }
              _saveData();
            },
          );
        },
        onCancelAutoVacate: () {
          t
            ..autoVacate = false
            ..vacateDate = '';
          _saveData();
        },
        onAddRent: (add, by) {
          _setPaid(t, paid + add);
          if (by == 'partner') _addPTxn('rent', add, _mKey, tid: t.id, note: t.name);
          _addLog('Rent: +₹$add', '${t.name} • By ${_who(by)}', 'rent', tenantId: t.id);
          _saveData();
        },
        onFullRent: (by) {
          final full = prevRaw + rent, diff = (full - paid).clamp(0, 9999999).toInt();
          _setPaid(t, full);
          if (diff > 0 && by == 'partner') _addPTxn('rent', diff, _mKey, tid: t.id, note: t.name);
          _addLog('Full Rent: ₹$full', '${t.name} • By ${_who(by)}', 'rent', tenantId: t.id);
          _saveData();
        },
        onAddDeposit: (add, by) {
          t.depositPaid += add;
          if (by == 'partner') _addPTxn('deposit', add, _mKey, tid: t.id, note: t.name);
          _addLog('Deposit: +₹$add', '${t.name} • By ${_who(by)}', 'deposit', tenantId: t.id);
          _saveData();
        },
        onResetRent: () async {
          if (await _confirm('Reset?', 'Set paid to ₹0?')) {
            _setPaid(t, 0);
            _partnerTxns.removeWhere((x) =>
                x['tenantId'] == t.id &&
                x['monthKey'] == _mKey &&
                x['kind'] == 'rent');
            _addLog('Rent Reset to ₹0', '${t.name} (${room.name}) • $_mName',
                'info', tenantId: t.id);
            _saveData();
          }
        },
      ),
    );
  }

  void _showVacatedSheet(RoomModel room, Tenant t) {
    final amtC = TextEditingController(text: '${_paid(t)}');
    final pRentTxns = _partnerTxns
        .where((x) =>
            x['tenantId'] == t.id &&
            x['monthKey'] == _mKey &&
            x['kind'] == 'rent')
        .toList();
    final pRentSum = pRentTxns.fold<int>(0, (a, x) => a + _i(x['amount'], 0));
    final pAmtC = TextEditingController(text: '$pRentSum');
    final totDue = _totalDue(t);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${t.name} (Vacated)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${room.name} • Bed ${t.bedIndex + 1}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              if (t.vacateNote.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(t.vacateNote, style: const TextStyle(fontSize: 12)),
              ],
              const SizedBox(height: 8),
              Text(
                '$_mName Rent: ₹${_rent(t)} • Paid: ₹${_paid(t)} • Due: ₹$totDue',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: totDue > 0 ? _red : _green,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amtC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Correct Paid Amount (₹)',
                  prefixText: '₹ ',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (pRentTxns.isNotEmpty) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: pAmtC,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: '$_pLabel Rent Collected (₹)',
                    prefixText: '₹ ',
                    helperText: 'Set 0 to remove partner rent entry',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              const Text(
                'Deposit adjust ചെയ്തിട്ടുണ്ടെങ്കിൽ, Deposit തുകയും + കിട്ടിയ പണവും ചേർത്തതാണ് Paid Amount.',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final taken = _tenants.any((x) =>
                  x.id != t.id &&
                  x.roomId == room.id &&
                  x.bedIndex == t.bedIndex &&
                  x.occupiesBedIn(_mKey));
              if (taken) {
                _msg('Bed ${t.bedIndex + 1} is already occupied.');
                return;
              }
              if (!await _confirm('Undo vacate for ${t.name}?',
                  'Deposit adjust ചെയ്തിരുന്നെങ്കിൽ Edit Tenant-ൽ പോയി Deposit വീണ്ടും ചേർക്കാൻ മറക്കരുത്.')) {
                return;
              }
              t
                ..isVacated = false
                ..lastMonth = ''
                ..vacateDate = ''
                ..autoVacate = false;
              _addLog('Vacate Undone: ${t.name}',
                  '${room.name} (Bed ${t.bedIndex + 1})', 'info',
                  tenantId: t.id);
              _saveData();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Undo Vacate', style: TextStyle(color: _blue)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              final newPaid = int.tryParse(amtC.text.trim()) ?? -1;
              if (newPaid < 0) {
                _msg('Enter a valid amount');
                return;
              }
              if (pRentTxns.isNotEmpty) {
                final newPRent = int.tryParse(pAmtC.text.trim()) ?? -1;
                if (newPRent < 0) {
                  _msg('Enter a valid partner amount');
                  return;
                }
                if (newPRent != pRentSum) {
                  _partnerTxns.removeWhere((x) =>
                      x['tenantId'] == t.id &&
                      x['monthKey'] == _mKey &&
                      x['kind'] == 'rent');
                  if (newPRent > 0) {
                    _addPTxn('rent', newPRent, _mKey,
                        tid: t.id, note: '${t.name} (Corrected)');
                  }
                }
              }
              final oldPaid = _paid(t);
              _setPaid(t, newPaid);
              _addLog(
                'Vacated Paid Fixed: ₹$oldPaid → ₹$newPaid',
                '${t.name} (${room.name}) • $_mName',
                'info',
                tenantId: t.id,
              );
              _saveData();
              Navigator.pop(ctx);
              _msg('Paid amount updated to ₹$newPaid');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
