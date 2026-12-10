import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/room.dart';
import '../models/tenant.dart';
import '../models/expense.dart';
import '../models/log_entry.dart';
import '../services/auth_service.dart';
import '../services/storage_service.dart';
import '../widgets/room_card.dart';
import '../widgets/expense_card.dart';
import '../widgets/summary_chips.dart';
import 'lock_screen.dart';

const _appVersion = 'v1.4.0';
const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFD97706);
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
    required String kind, // 'rent' | 'deposit' | 'handover'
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

          if (beforeDue) {
            _setRent(t, 0, _key(fromDate));
          }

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
      if (prevRem > 0 || curOverdue) {
        s.overdueList.add(t);
      }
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
      pin: _appPin,
      lock: _lockEnabled,
      dark: _darkMode,
    );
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

  Widget _whoSelector(String current, void Function(String v) onChanged) {
    Widget chip(String val, String label) {
      final sel = current == val;
      return Expanded(
        child: InkWell(
          onTap: () => onChanged(val),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
            decoration: BoxDecoration(
              color: sel
                  ? (val == 'partner'
                      ? _purple.withOpacity(0.15)
                      : _blue.withOpacity(0.15))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: sel
                    ? (val == 'partner' ? _purple : _blue)
                    : Colors.grey.shade400,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  sel ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 15,
                  color: sel
                      ? (val == 'partner' ? _purple : _blue)
                      : Colors.grey.shade600,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: sel ? FontWeight.bold : FontWeight.w500,
                      color: sel
                          ? (val == 'partner' ? _purple : _blue)
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('me', 'Me'),
        const SizedBox(width: 8),
        chip('partner', _pLabel),
      ],
    );
  }

  Widget _card(Widget child, {double r = 14, double mb = 10}) => Card(
        elevation: 0,
        margin: EdgeInsets.only(bottom: mb),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: BorderSide(color: Colors.grey.shade300),
        ),
        child: child,
      );

  Widget _iconBox(IconData i, Color fg, Color bg,
          {double pad = 10, double size = 24}) =>
      Container(
        padding: EdgeInsets.all(pad),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Icon(i, color: fg, size: size),
      );

  Widget _list<T>(List<T> items, Widget Function(T) item, String empty) =>
      items.isEmpty
          ? Center(
              child: Text(empty, style: TextStyle(color: Colors.grey.shade600)))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
              itemCount: items.length,
              itemBuilder: (_, i) => item(items[i]),
            );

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

  void _showPartnerDialog() {
    final nameC = TextEditingController(text: _pLabel);
    final handC = TextEditingController();
    final noteC = TextEditingController();

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) {
          final mRent = _partnerCollectedInMonth(_mKey, kind: 'rent');
          final mDep = _partnerCollectedInMonth(_mKey, kind: 'deposit');
          final mExp = _partnerExpensesInMonth(_mKey);
          final mHand = _partnerHandoverInMonth(_mKey);
          final mNet = mRent + mDep - mExp - mHand;
          final allNet = _partnerNetOverall();
          final recent = _partnerTxns.take(6).toList();

          Widget statRow(String l, int v, {Color? c, bool bold = false}) =>
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                bold ? FontWeight.bold : FontWeight.normal)),
                    Text(
                      v < 0 ? '-₹${-v}' : '₹$v',
                      style: TextStyle(
                          fontSize: 12,
                          color: c,
                          fontWeight:
                              bold ? FontWeight.bold : FontWeight.w600),
                    ),
                  ],
                ),
              );

          return AlertDialog(
            title: Row(children: [
              const Icon(Icons.handshake_outlined, color: _purple),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Partner: $_pLabel',
                    style: const TextStyle(fontSize: 17)),
              ),
            ]),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: nameC,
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
                          final nm = nameC.text.trim();
                          setSt(() {
                            _partnerName = nm.isEmpty ? 'Partner' : nm;
                          });
                          _saveData();
                          _msg('Partner name saved: $_pLabel');
                        },
                        child: const Text('Save'),
                      ),
                    ]),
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
                          Text('$_mName Summary ($_pLabel)',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 12.5)),
                          const SizedBox(height: 4),
                          statRow('Rent Collected', mRent, c: _green),
                          statRow('Deposit Collected', mDep, c: Colors.teal),
                          statRow('Expenses Paid', mExp, c: _red),
                          if (mHand > 0)
                            statRow('Handed Over to Me', mHand, c: _blue),
                          const Divider(height: 12),
                          statRow('$_mName Balance with $_pLabel', mNet,
                              c: mNet >= 0 ? _purple : _red, bold: true),
                          statRow('Overall Balance with $_pLabel', allNet,
                              c: allNet >= 0 ? _purple : _red, bold: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text('Record Handover (Partner → Me):',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: handC,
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
                          controller: noteC,
                          decoration: const InputDecoration(
                            labelText: 'Note (Cash/UPI)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style:
                            FilledButton.styleFrom(backgroundColor: _purple),
                        icon: const Icon(Icons.check_circle_outline, size: 17),
                        label: const Text('Record Handover'),
                        onPressed: () {
                          final amt = _i(handC.text.trim(), 0);
                          if (amt <= 0) {
                            _msg('Enter handover amount');
                            return;
                          }
                          final nt = noteC.text.trim();
                          _recordPartnerTxn(
                            kind: 'handover',
                            amount: amt,
                            monthKey: _mKey,
                            note: nt,
                          );
                          _addLog(
                            'Partner Handover: ₹$amt',
                            'From $_pLabel${nt.isNotEmpty ? ' ($nt)' : ''} • $_mName',
                            'rent',
                          );
                          handC.clear();
                          noteC.clear();
                          _saveData();
                          setSt(() {});
                          _msg('Recorded ₹$amt received from $_pLabel.');
                        },
                      ),
                    ),
                    if (recent.isNotEmpty) ...[
                      const Divider(height: 18),
                      Text('Recent $_pLabel Transactions:',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 11.5)),
                      const SizedBox(height: 4),
                      for (final x in recent)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${x['kind'] == 'handover' ? 'Handover' : (x['kind'] == 'deposit' ? 'Deposit' : 'Rent')}: ₹${x['amount']}${_s(x['note']).isNotEmpty ? ' (${x['note']})' : ''} • ${x['time']}',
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
                      'EasyRent Partner Summary ($_pLabel - $_mName)\nRent Collected: ₹$mRent\nDeposit Collected: ₹$mDep\nExpenses Paid: ₹$mExp\nHanded Over: ₹$mHand\n$_mName Net Balance: ₹$mNet\nOverall Balance: ₹$allNet');
                },
                child: const Text('Share'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showLockDialog() {
    final pinC = TextEditingController(text: _appPin);
    var on = _lockEnabled;
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Row(children: [
            Icon(Icons.fingerprint, color: _blue),
            SizedBox(width: 8),
            Text('App Lock Settings')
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
            if (_lockEnabled)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  setState(() => _isLocked = true);
                },
                child: const Text('Lock Now'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (pinC.text.trim().length < 4) {
                  _msg('PIN must be at least 4 digits!');
                  return;
                }
                setState(() {
                  _lockEnabled = on;
                  _appPin = pinC.text.trim();
                });
                _saveLock();
                Navigator.pop(ctx);
                _msg(on ? 'App Lock Enabled!' : 'App Lock Disabled.');
              },
              child: const Text('Save'),
            ),
          ],
        ),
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

  void _showExpenseDialog({ExpenseItem? exp}) {
    const cats = [
      'Rent', 'Electricity', 'Water', 'Maintenance',
      'Wifi', 'Cleaning', 'Salary', 'Other'
    ];
    final titleC = TextEditingController(text: exp?.title ?? ''),
        amtC = TextEditingController(text: exp == null ? '' : '${exp.amount}');
    final today = DateTime.now();
    var date = exp != null
        ? (DateTime.tryParse(exp.date) ?? today)
        : (_key(today) == _mKey ? today : DateTime(_month.year, _month.month));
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
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                _whoSelector(paidBy, (v) => setSt(() => paidBy = v)),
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
                    child: Text(_fmt(_iso(date))),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (exp != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _deleteExpense(exp);
                },
                child: const Text('Delete', style: TextStyle(color: Colors.red)),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final amt = _i(amtC.text.trim(), 0);
                if (amt <= 0) {
                  _msg('Enter a valid amount');
                  return;
                }
                final title =
                    titleC.text.trim().isEmpty ? cat : titleC.text.trim();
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
                  exp == null
                      ? 'Expense Added: $title'
                      : 'Expense Edited: $title',
                  '₹$amt • $cat • Paid by ${_whoLabel(paidBy)} • ${_key(date)}',
                  'expense',
                );
                _saveData();
                Navigator.pop(ctx);
              },
              child: Text(exp == null ? 'Save' : 'Update'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRoomDialog({RoomModel? room}) {
    final nameC = TextEditingController(text: room?.name ?? ''),
        floorC = TextEditingController(
            text: room?.floor ?? _selectedFloor ?? 'First Floor'),
        bedsC = TextEditingController(text: '${room?.totalBeds ?? 4}'),
        rentC = TextEditingController(text: '${room?.defaultRent ?? 4000}');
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
          if (room != null)
            TextButton(
              onPressed: () async {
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
                if (mounted) Navigator.pop(context);
              },
              child:
                  const Text('Delete Room', style: TextStyle(color: Colors.red)),
            ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final name = nameC.text.trim(),
                  beds = _i(bedsC.text, 4).clamp(1, 20);
              if (name.isEmpty) {
                _msg('Enter room name');
                return;
              }
              if (room != null &&
                  _tenants.any((t) =>
                      t.roomId == room.id &&
                      !t.isVacated &&
                      t.lastMonth.isEmpty &&
                      t.bedIndex >= beds)) {
                _msg('Vacate tenants in beds above $beds first');
                return;
              }
              final r = room ??
                  RoomModel(
                      id: _id(),
                      name: '',
                      floor: '',
                      totalBeds: 4,
                      defaultRent: 4000);
              r.name = name;
              r.floor = floorC.text.trim().isEmpty
                  ? 'Ground Floor'
                  : floorC.text.trim();
              r.totalBeds = beds;
              r.defaultRent = _i(rentC.text, 4000);
              if (room == null) _rooms.add(r);
              _addLog(
                room == null
                    ? 'New Room Created: $name'
                    : 'Room Updated: $name',
                '${r.floor} • $beds beds',
                'info',
              );
              _saveData();
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showTenantForm(RoomModel room, int bed, Tenant? t) {
    final nameC = TextEditingController(text: t?.name ?? ''),
        phoneC = TextEditingController(text: t?.phone ?? ''),
        rentC =
            TextEditingController(text: '${t?.monthlyRent ?? room.defaultRent}'),
        dueC = TextEditingController(text: '${t?.dueDay ?? 5}'),
        depTC = TextEditingController(text: '${t?.depositAmount ?? 2000}'),
        depPC = TextEditingController(text: '${t?.depositPaid ?? 2000}');
    var depCollectedBy = 'me';
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text(t == null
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
                if (t == null) ...[
                  const SizedBox(height: 2),
                  const Text('Deposit Collected By:',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  _whoSelector(depCollectedBy,
                      (v) => setSt(() => depCollectedBy = v)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (nameC.text.trim().isEmpty) {
                  _msg('Enter tenant name');
                  return;
                }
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
                n.name = nameC.text.trim();
                n.phone = phoneC.text.trim();
                n.monthlyRent = _i(rentC.text, room.defaultRent);
                n.dueDay = _i(dueC.text, 5).clamp(1, 31);
                n.depositAmount = _i(depTC.text, 0);
                n.depositPaid = _i(depPC.text, 0);
                final snap = _payments[_mKey]?[n.id];
                if (t != null && snap is Map) snap['rent'] = n.monthlyRent;
                if (t == null) {
                  _tenants.add(n);
                  if (depCollectedBy == 'partner' && n.depositPaid > 0) {
                    _recordPartnerTxn(
                      kind: 'deposit',
                      amount: n.depositPaid,
                      monthKey: _mKey,
                      tenantId: n.id,
                      note: '${n.name} (${room.name})',
                    );
                  }
                }
                _addLog(
                  t == null
                      ? 'New Tenant Joined: ${n.name}'
                      : 'Tenant Edited: ${n.name}',
                  t == null
                      ? '${room.name} (Bed ${bed + 1})${n.depositPaid > 0 ? ' • Dep ₹${n.depositPaid} (${_whoLabel(depCollectedBy)})' : ''}'
                      : room.name,
                  t == null ? 'deposit' : 'info',
                  tenantId: n.id,
                );
                _saveData();
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showProRataDialog(RoomModel room, Tenant t, VoidCallback onApplied) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final lastDue = _lastDueDate(t, today);
    final sinceDueDays = _daysBetween(lastDue, today);
    final daysC = TextEditingController(text: '$sinceDueDays');
    final perDay = t.monthlyRent / 30.0;
    var calcAmt = (perDay * sinceDueDays).round();
    final amtC = TextEditingController(text: '$calcAmt');

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) {
          final refund = t.depositPaid - calcAmt;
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
                      'Monthly Rent: ₹${t.monthlyRent}/month (₹${perDay.toStringAsFixed(1)}/day)\nLast Due: ${_fmt(_iso(lastDue))} → Today: $sinceDueDays days\nDeposit Held: ₹${t.depositPaid}',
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
                    onChanged: (v) {
                      setSt(() => calcAmt = _i(v.trim(), 0));
                    },
                  ),
                  if (t.depositPaid > 0) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Deposit Adjustment Preview:',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 12)),
                          const SizedBox(height: 2),
                          Text(
                            refund >= 0
                                ? 'Deposit ₹${t.depositPaid} - Rent ₹$calcAmt = Refund ₹$refund'
                                : 'Deposit ₹${t.depositPaid} - Rent ₹$calcAmt = Balance Due ₹${-refund}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: refund >= 0 ? _green : _red,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              if (t.depositPaid > 0)
                OutlinedButton(
                  onPressed: () {
                    final finalRent = _i(amtC.text.trim(), 0);
                    if (finalRent < 0) {
                      _msg('Enter a valid amount');
                      return;
                    }
                    final deduct = finalRent.clamp(0, t.depositPaid);
                    _setRent(t, finalRent);
                    if (deduct > 0) {
                      t.depositPaid -= deduct;
                      _setPaid(t, _paid(t) + deduct);
                    }
                    _addLog(
                      '30-Day Rent Adjusted from Deposit: ₹$deduct',
                      '${t.name} (${room.name}) • ${daysC.text.trim()}d • Rent ₹$finalRent • $_mName',
                      'deposit',
                      tenantId: t.id,
                    );
                    _saveData();
                    Navigator.pop(ctx);
                    onApplied();
                    _msg(
                        'Rent set to ₹$finalRent & ₹$deduct adjusted from deposit.');
                  },
                  child: const Text('Adjust Deposit'),
                ),
              FilledButton(
                onPressed: () {
                  final finalRent = _i(amtC.text.trim(), 0);
                  if (finalRent < 0) {
                    _msg('Enter a valid amount');
                    return;
                  }
                  _setRent(t, finalRent);
                  _addLog(
                    '30-Day Rent Updated: ₹$finalRent',
                    '${t.name} (${room.name}) • ${daysC.text.trim()} days • $_mName',
                    'info',
                    tenantId: t.id,
                  );
                  _saveData();
                  Navigator.pop(ctx);
                  onApplied();
                  _msg('$_mName rent updated to ₹$finalRent');
                },
                child: const Text('Set Rent'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showSettlementDialog(RoomModel room, Tenant t,
      {VoidCallback? onCompleted}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var vDate = t.vacateDate.isNotEmpty
        ? (DateTime.tryParse(t.vacateDate) ?? today)
        : (_key(today) == _mKey
            ? today
            : DateTime(_month.year, _month.month, 15));
    vDate = DateTime(vDate.year, vDate.month, vDate.day);
    final initCalc = _vacateCalcFor(t, vDate);
    var fromDate = initCalc['fromDate'] as DateTime;
    final perDay = t.monthlyRent / 30.0;
    final initDays = initCalc['days'] as int;
    final initRent = initCalc['proRent'] as int;

    final daysC = TextEditingController(text: '$initDays');
    final rentC = TextEditingController(text: '$initRent');
    final extraC = TextEditingController(text: '0');
    var autoAdjustDep = t.depositPaid > 0 ? t.autoSettleDeposit : false;
    var markBalancePaid = true;
    var finalCollectedBy = 'me';

    String buildReceipt({
      required String fromDateIso,
      required String vDateIso,
      required String daysTxt,
      required int prevDue,
      required int proRent,
      required int extra,
      required int paidNow,
      required int depUsed,
      required int netSettle,
    }) {
      final b = StringBuffer()
        ..writeln('=== FINAL SETTLEMENT RECEIPT ===')
        ..writeln('Tenant: ${t.name} (${room.name} - Bed ${t.bedIndex + 1})')
        ..writeln('From (Last Due): ${_fmt(fromDateIso)}')
        ..writeln('Vacate Date: ${_fmt(vDateIso)} ($daysTxt days)');
      if (prevDue > 0) b.writeln('Prev Month Balance: ₹$prevDue');
      b.writeln('Rent ($daysTxt/30d): ₹$proRent');
      if (extra > 0) b.writeln('Extra Charges: ₹$extra');
      b.writeln('Total Charges: ₹${prevDue + proRent + extra}');
      if (paidNow > 0) b.writeln('Already Paid: -₹$paidNow');
      if (depUsed > 0) b.writeln('Security Deposit Held: -₹$depUsed');
      b.writeln('--------------------------------');
      if (netSettle > 0) {
        b.writeln('REFUND TO TENANT: ₹$netSettle');
      } else if (netSettle < 0) {
        b.writeln('COLLECT FROM TENANT: ₹${-netSettle}');
      } else {
        b.writeln('STATUS: FULLY SETTLED (₹0)');
      }
      return b.toString();
    }

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) {
          final calc = _vacateCalcFor(t, vDate, customFrom: fromDate);
          final fromDateIso = _iso(fromDate);
          final vDateIso = _iso(vDate);
          final vMonth = calc['vMonth'] as String;
          final beforeDue = calc['beforeDue'] as bool;
          final isFuture = vDateIso.compareTo(_iso(DateTime.now())) > 0;
          final prevDue = calc['prevDue'] as int;
          final paidNow = calc['paidNow'] as int;
          final proRent = _i(rentC.text.trim(), 0).clamp(0, 9999999);
          final extra = _i(extraC.text.trim(), 0).clamp(0, 9999999);
          final totalMonthCharge = proRent + extra;
          final totalCharges = prevDue + totalMonthCharge;
          final remBeforeDep = totalCharges - paidNow;
          final depUsed = autoAdjustDep ? t.depositPaid : 0;
          final netSettle = depUsed - remBeforeDep;

          Widget row(String l, String v, {Color? c, bool bold = false}) =>
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(l,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  bold ? FontWeight.bold : FontWeight.normal)),
                    ),
                    const SizedBox(width: 8),
                    Text(v,
                        style: TextStyle(
                            fontSize: 12,
                            color: c,
                            fontWeight:
                                bold ? FontWeight.bold : FontWeight.w600)),
                  ],
                ),
              );

          return AlertDialog(
            title: const Row(children: [
              Icon(Icons.exit_to_app, color: _red),
              SizedBox(width: 8),
              Expanded(
                child: Text('Vacate & Settlement',
                    style: TextStyle(fontSize: 17)),
              ),
            ]),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final p = await showDatePicker(
                              context: ctx,
                              initialDate: fromDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (p != null) {
                              final cleanP = DateTime(p.year, p.month, p.day);
                              final d = _daysBetween(cleanP, vDate);
                              setSt(() {
                                fromDate = cleanP;
                                daysC.text = '$d';
                                rentC.text = '${(perDay * d).round()}';
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'From (Last Due)',
                              border: OutlineInputBorder(),
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 10),
                            ),
                            child: Text(
                              _fmt(fromDateIso),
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
                              context: ctx,
                              initialDate: vDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (p != null) {
                              final cleanV = DateTime(p.year, p.month, p.day);
                              final newFrom = _lastDueDate(t, cleanV);
                              final d = _daysBetween(newFrom, cleanV);
                              setSt(() {
                                vDate = cleanV;
                                fromDate = newFrom;
                                daysC.text = '$d';
                                rentC.text = '${(perDay * d).round()}';
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText:
                                  isFuture ? 'Vacate (Auto)' : 'Vacate Date',
                              border: const OutlineInputBorder(),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 10),
                            ),
                            child: Text(
                              _fmt(vDateIso),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 12.5),
                            ),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text(
                      'Due Day: ${t.dueDay} • ₹${perDay.toStringAsFixed(1)}/day${isFuture ? ' • Future date → Auto-Vacate' : ''}',
                      style:
                          TextStyle(fontSize: 11, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: daysC,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Days (/30)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            final d = double.tryParse(v.trim());
                            if (d != null && d >= 0) {
                              setSt(() {
                                rentC.text = '${(perDay * d).round()}';
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: rentC,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Pro-Rata Rent (Editable)',
                            prefixText: '₹ ',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setSt(() {}),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    TextField(
                      controller: extraC,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Extra Charges / Deductions (Elec, Damage)',
                        prefixText: '₹ ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setSt(() {}),
                    ),
                    if (t.depositPaid > 0)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: autoAdjustDep,
                        onChanged: (v) =>
                            setSt(() => autoAdjustDep = v == true),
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
                        value: markBalancePaid,
                        onChanged: (v) =>
                            setSt(() => markBalancePaid = v == true),
                        title: Text(
                          'Mark remaining ₹${-netSettle} as paid now',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      if (markBalancePaid) ...[
                        _whoSelector(finalCollectedBy,
                            (v) => setSt(() => finalCollectedBy = v)),
                        const SizedBox(height: 6),
                      ],
                    ],
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (netSettle >= 0 ? _green : _red)
                            .withOpacity(0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (netSettle >= 0 ? _green : _red)
                              .withOpacity(0.35),
                        ),
                      ),
                      child: Column(
                        children: [
                          if (prevDue > 0)
                            row('Prev Month Balance', '₹$prevDue', c: _red),
                          row('Rent (${daysC.text.trim()}d from ${_fmt(fromDateIso)})',
                              '₹$proRent'),
                          if (extra > 0) row('Extra Charges', '₹$extra'),
                          if (paidNow > 0)
                            row('Already Paid', '-₹$paidNow', c: _green),
                          if (autoAdjustDep && t.depositPaid > 0)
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
                          final txt = buildReceipt(
                            fromDateIso: fromDateIso,
                            vDateIso: vDateIso,
                            daysTxt: daysC.text.trim(),
                            prevDue: prevDue,
                            proRent: proRent,
                            extra: extra,
                            paidNow: paidNow,
                            depUsed: depUsed,
                            netSettle: netSettle,
                          );
                          Share.share(txt);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              if (isFuture)
                FilledButton.tonal(
                  onPressed: () {
                    if (beforeDue) _setRent(t, 0, _key(fromDate));
                    _setRent(t, totalMonthCharge, vMonth);
                    t.vacateDate = vDateIso;
                    t.autoVacate = true;
                    t.autoSettleDeposit = autoAdjustDep;
                    t.vacateNote =
                        'Auto-vacate ${_fmt(vDateIso)} (${_fmt(fromDateIso)}→${_fmt(vDateIso)}, ${daysC.text.trim()}d) • Rent ₹$totalMonthCharge';
                    _addLog(
                      'Auto-Vacate Scheduled: ${t.name}',
                      '${room.name} • ${_fmt(fromDateIso)}→${_fmt(vDateIso)} (${daysC.text.trim()}d) • Rent ₹$totalMonthCharge',
                      'info',
                      tenantId: t.id,
                    );
                    _saveData();
                    Navigator.pop(ctx);
                    onCompleted?.call();
                    _msg(
                        '${t.name} will auto-vacate on ${_fmt(vDateIso)}.');
                  },
                  child: const Text('Schedule Auto-Vacate'),
                ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _red),
                onPressed: () {
                  if (beforeDue) _setRent(t, 0, _key(fromDate));
                  _setRent(t, totalMonthCharge, vMonth);
                  var cashCollected = 0;
                  if (autoAdjustDep && t.depositPaid > 0) {
                    final needed = remBeforeDep.clamp(0, 9999999);
                    final fromDep = needed.clamp(0, t.depositPaid);
                    final extraCash = needed - fromDep;
                    cashCollected = markBalancePaid ? extraCash : 0;
                    final paidAdd = fromDep + cashCollected;
                    if (paidAdd > 0) {
                      _setPaid(t, _paid(t, vMonth) + paidAdd, vMonth);
                    }
                    t.depositPaid = 0;
                  } else if (markBalancePaid && remBeforeDep > 0) {
                    cashCollected = remBeforeDep;
                    _setPaid(t, _paid(t, vMonth) + cashCollected, vMonth);
                  }
                  if (cashCollected > 0 && finalCollectedBy == 'partner') {
                    _recordPartnerTxn(
                      kind: 'rent',
                      amount: cashCollected,
                      monthKey: vMonth,
                      tenantId: t.id,
                      note: '${t.name} (${room.name}) Final Settlement',
                    );
                  }
                  final settleLabel = netSettle > 0
                      ? 'Refund ₹$netSettle'
                      : (netSettle < 0
                          ? (markBalancePaid
                              ? 'Collected ₹${-netSettle} (${_whoLabel(finalCollectedBy)})'
                              : 'Pending Due ₹${-netSettle}')
                          : 'Settled ₹0');
                  t.lastMonth = vMonth;
                  t.vacateDate = vDateIso;
                  t.isVacated = true;
                  t.autoVacate = false;
                  t.vacateNote =
                      'Vacated ${_fmt(vDateIso)} (${_fmt(fromDateIso)}→${_fmt(vDateIso)}, ${daysC.text.trim()}d) • Rent ₹$proRent${extra > 0 ? ' + Extra ₹$extra' : ''} • $settleLabel';
                  _addLog(
                    'Settled & Vacated: ${t.name}',
                    '${room.name} (Bed ${t.bedIndex + 1}) • ${t.vacateNote}',
                    'deposit',
                    tenantId: t.id,
                  );
                  _saveData();
                  Navigator.pop(ctx);
                  onCompleted?.call();
                  _msg('${t.name} vacated & bed is now vacant ($settleLabel).');
                },
                child: const Text('Settle & Vacate Now'),
              ),
            ],
          );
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
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(t.vacateNote, style: const TextStyle(fontSize: 12)),
              ),
            const SizedBox(height: 8),
            Text(
                '$_mName Rent: ₹${_rent(t)} • Paid: ₹${_paid(t)}${totalDue > 0 ? ' • Unpaid Due: ₹$totalDue' : ' • Settled ✓'}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: totalDue > 0 ? _red : _green,
                )),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Share.share(
                  'EasyRent Vacate Summary\nTenant: ${t.name} (${room.name})\n${t.vacateNote}\nRent: ₹${_rent(t)} | Paid: ₹${_paid(t)}');
            },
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
                _msg('Bed ${t.bedIndex + 1} is already assigned to another tenant.');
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
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showBedSheet(RoomModel room, int bed, Tenant? t) {
    if (t == null) {
      _showTenantForm(room, bed, null);
      return;
    }
    final paid = _paid(t),
        rent = _rent(t),
        prevRaw = _prevDueRaw(t),
        prevRem = _prevDueRemaining(t),
        curRem = _curRentRemaining(t),
        totalDue = _totalDue(t),
        depBal = (t.depositAmount - t.depositPaid).clamp(0, t.depositAmount);
    final rentC = TextEditingController(), depC = TextEditingController();
    final logs = _logs.where((l) => l.tenantId == t.id).take(8).toList();
    var collectedBy = 'me';
    void close() => Navigator.pop(context);

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Row(children: [
            Expanded(
                child: Text('${t.name} (${room.name})',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold))),
            IconButton(
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () {
                  close();
                  _showTenantForm(room, bed, t);
                }),
            IconButton(
              tooltip: 'Vacate & Settlement',
              icon: const Icon(Icons.person_remove_outlined,
                  color: Colors.red, size: 20),
              onPressed: () =>
                  _showSettlementDialog(room, t, onCompleted: close),
            ),
          ]),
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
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
                              t.autoVacate = false;
                              t.vacateDate = '';
                              _addLog('Auto-Vacate Cancelled: ${t.name}',
                                  room.name, 'info',
                                  tenantId: t.id);
                              _saveData();
                              close();
                              _msg('Scheduled auto-vacate cancelled.');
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
                        if (prevRaw > 0) ...[
                          Text(
                            'Prev Balance (Carry Forward): ₹$prevRaw${prevRem != prevRaw ? ' • Rem: ₹$prevRem' : ''}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: prevRem > 0 ? _red : _green,
                            ),
                          ),
                          const SizedBox(height: 2),
                        ],
                        Text(
                            'Current Rent ($_mName): ₹$rent • Due Day: ${t.dueDay}'),
                        Text(
                          'Paid ($_mName): ₹$paid • Current Bal: ₹$curRem',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: curRem == 0
                                ? _green
                                : (_overdue(t, _mKey) ? _red : _blue),
                          ),
                        ),
                        if (prevRaw > 0)
                          Text(
                            'Total Due Now: ₹$totalDue',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: totalDue == 0 ? _green : _red,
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
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calculate_outlined, size: 16),
                        label: const Text('30-Day Calc',
                            style: TextStyle(fontSize: 12)),
                        onPressed: () => _showProRataDialog(room, t, close),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.exit_to_app,
                            size: 16, color: _red),
                        label: const Text('Vacate & Settle',
                            style: TextStyle(fontSize: 12, color: _red)),
                        onPressed: () =>
                            _showSettlementDialog(room, t, onCompleted: close),
                      ),
                    ),
                  ]),
                  if (t.phone.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(children: [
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
                            final body = prevRem > 0
                                ? 'Hello ${t.name}, your rent details for $_mName:\nPrev Balance: ₹$prevRem\nCurrent Rent: ₹$curRem\nTotal Due: ₹$totalDue\nPlease pay at the earliest. Thank you.'
                                : 'Hello ${t.name}, regarding your rent for $_mName (Balance: ₹$curRem).';
                            final msg = Uri.encodeComponent(body);
                            launchUrl(
                              Uri.parse('https://wa.me/91$phone?text=$msg'),
                              mode: LaunchMode.externalApplication,
                            );
                          },
                        ),
                      ),
                    ]),
                  ],
                  const SizedBox(height: 10),
                  const Text('Collected By:',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  _whoSelector(
                      collectedBy, (v) => setSt(() => collectedBy = v)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: _tf(rentC, 'Add Rent (₹)', digits: true)),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: () {
                        final add = _i(rentC.text, 0);
                        if (add > 0) {
                          _setPaid(t, (paid + add).clamp(0, 9999999));
                          if (collectedBy == 'partner') {
                            _recordPartnerTxn(
                              kind: 'rent',
                              amount: add,
                              monthKey: _mKey,
                              tenantId: t.id,
                              note: '${t.name} (${room.name})',
                            );
                          }
                          _addLog(
                              'Rent Received: +₹$add',
                              '${t.name} (${room.name}) • By ${_whoLabel(collectedBy)} • $_mName',
                              'rent',
                              tenantId: t.id);
                          _saveData();
                        }
                        close();
                      },
                      child: const Text('Add'),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: () {
                        final fullPay = prevRaw + rent;
                        final diff = (fullPay - paid).clamp(0, 9999999);
                        _setPaid(t, fullPay);
                        if (diff > 0 && collectedBy == 'partner') {
                          _recordPartnerTxn(
                            kind: 'rent',
                            amount: diff,
                            monthKey: _mKey,
                            tenantId: t.id,
                            note: '${t.name} (${room.name})',
                          );
                        }
                        _addLog(
                            'Full Rent Paid: ₹$fullPay',
                            '${t.name} (${room.name}) • By ${_whoLabel(collectedBy)} • $_mName',
                            'rent',
                            tenantId: t.id);
                        _saveData();
                        close();
                      },
                      child: const Text('Full'),
                    ),
                  ]),
                  Row(children: [
                    Expanded(child: _tf(depC, 'Add Deposit (₹)', digits: true)),
                    const SizedBox(width: 6),
                    FilledButton.tonal(
                      onPressed: () {
                        final add = _i(depC.text, 0);
                        if (add > 0) {
                          t.depositPaid =
                              (t.depositPaid + add).clamp(0, 999999);
                          if (collectedBy == 'partner') {
                            _recordPartnerTxn(
                              kind: 'deposit',
                              amount: add,
                              monthKey: _mKey,
                              tenantId: t.id,
                              note: '${t.name} (${room.name})',
                            );
                          }
                          _addLog(
                              'Deposit Received: +₹$add',
                              '${t.name} (${room.name}) • By ${_whoLabel(collectedBy)}',
                              'deposit',
                              tenantId: t.id);
                          _saveData();
                        }
                        close();
                      },
                      child: const Text('Add Dep'),
                    ),
                  ]),
                  if (logs.isNotEmpty) ...[
                    const Divider(height: 22),
                    const Text('Recent Activity / Payment History:',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    const SizedBox(height: 6),
                    for (final l in logs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(children: [
                          Icon(
                            l.type == 'rent'
                                ? Icons.check_circle_outline
                                : Icons.history,
                            size: 14,
                            color: _green,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text('${l.title} • ${l.time}',
                                style: const TextStyle(fontSize: 11)),
                          ),
                        ]),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (paid > 0)
              TextButton(
                onPressed: () async {
                  if (!await _confirm('Reset rent?',
                      'Paid amount for $_mName will become ₹0.')) {
                    return;
                  }
                  _setPaid(t, 0);
                  _partnerTxns.removeWhere((x) =>
                      x['tenantId'] == t.id &&
                      x['monthKey'] == _mKey &&
                      x['kind'] == 'rent');
                  _addLog('Rent Reset to ₹0',
                      '${t.name} (${room.name}) • $_mName', 'info',
                      tenantId: t.id);
                  _saveData();
                  if (mounted) close();
                },
                child: const Text('Reset Rent',
                    style: TextStyle(color: Colors.red)),
              ),
            TextButton(onPressed: close, child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  void _remind(Tenant t) {
    final prevRem = _prevDueRemaining(t);
    final curRem = _curRentRemaining(t);
    final total = prevRem + curRem;
    if (prevRem > 0) {
      Share.share(
          'Hi ${t.name}, your rent details for $_mName:\nPrev Balance: ₹$prevRem\nCurrent Rent: ₹$curRem\nTotal Due: ₹$total\nPlease pay at the earliest. Thank you.');
    } else {
      Share.share(
          'Hi ${t.name}, your rent of ₹$curRem for $_mName was due on ${_fmt(_iso(_due(t, _mKey)))}. Please pay at the earliest. Thank you.');
    }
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
    if (s.prevDue > 0) {
      b.writeln('Carry Forward (Prev Due): ₹${s.prevDue}');
    }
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
      final pNet = pRent + pDep - pExp - pHand;
      b.writeln('\n=== PARTNER SUMMARY ($_pLabel) ===');
      b.writeln(
          ' • Collected: ₹${pRent + pDep} (Rent ₹$pRent | Dep ₹$pDep)');
      b.writeln(' • Expenses Paid: ₹$pExp | Handed Over: ₹$pHand');
      b.writeln(
          ' • $_mName Balance: ₹$pNet | Overall Balance: ₹${_partnerNetOverall()}');
    }

    if (s.overdueList.isNotEmpty) {
      b.writeln('\n=== OVERDUE ===');
      for (final t in s.overdueList) {
        final prevRem = _prevDueRemaining(t);
        final curRem = _curRentRemaining(t);
        final tot = prevRem + curRem;
        if (prevRem > 0) {
          b.writeln(
              ' ! ${t.name} (${_roomName(t.roomId)}): Total ₹$tot • ${_lateText(t)}');
          b.writeln('   Prev Due: ₹$prevRem | Current Rent Due: ₹$curRem');
        } else {
          b.writeln(
              ' ! ${t.name} (${_roomName(t.roomId)}): ₹$curRem • ${_lateText(t)}');
        }
      }
    }

    b.writeln('\n=== BY ROOM ===');
    for (final r in _rooms) {
      b.writeln('[${r.name} - ${r.floor}]');
      final rt = act.where((t) => t.roomId == r.id).toList();
      if (rt.isEmpty) b.writeln(' All beds vacant');
      for (final t in rt) {
        final prevRaw = _prevDueRaw(t);
        final prevRem = _prevDueRemaining(t);
        final curRem = _curRentRemaining(t);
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
      final f = StorageService.writeTempFile(
          'EasyRent_$_mKey.csv', rows.join('\n'));
      await Share.shareXFiles([XFile(f.path)], text: 'EasyRent $_mName');
    } catch (e) {
      _msg('Export failed: $e');
    }
  }

  void _showReportDialog() {
    final text = _reportText(), od = _summary().overdueList;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Report - $_mName'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(text,
                    style:
                        const TextStyle(fontSize: 12, fontFamily: 'monospace')),
                if (od.isNotEmpty) ...[
                  const Divider(height: 24),
                  const Text('Send rent reminder',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  for (final t in od)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${t.name} • ₹${_totalDue(t)}'),
                      subtitle: Text(
                        _prevDueRemaining(t) > 0
                            ? 'Prev ₹${_prevDueRemaining(t)} + Cur ₹${_curRentRemaining(t)} • ${_lateText(t)}'
                            : _lateText(t),
                      ),
                      trailing: IconButton(
                          icon: const Icon(Icons.send, color: _green),
                          onPressed: () => _remind(t)),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                _msg('Copied!');
              },
              child: const Text('Copy')),
          TextButton(onPressed: _shareCsv, child: const Text('CSV')),
          FilledButton(
              onPressed: () => Share.share(text), child: const Text('Share')),
        ],
      ),
    );
  }

  void _showBackupDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Row(children: [
            Icon(Icons.cloud_sync_outlined, color: _blue),
            SizedBox(width: 8),
            Text('Backup & Restore')
          ]),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      'App Version: $_appVersion • Partner: $_pLabel\nRooms: ${_rooms.length} | Tenants: ${_tenants.length} | Expenses: ${_expenses.length}\nLast Backup: $_lastBackup',
                      style: const TextStyle(fontSize: 12, color: Colors.black87),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () async {
                      _lastBackup = _nowStamp();
                      _saveData();
                      setSt(() {});
                      final json = jsonEncode(_backupMap());
                      try {
                        final f = StorageService.writeTempFile(
                            'EasyRent_Backup.json', json);
                        await Share.shareXFiles([XFile(f.path)],
                            text: 'EasyRent Backup ($_lastBackup)');
                      } catch (_) {
                        Share.share(json);
                      }
                    },
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Export Backup File (.json)'),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: () {
                      _lastBackup = _nowStamp();
                      _saveData();
                      setSt(() {});
                      Clipboard.setData(
                          ClipboardData(text: jsonEncode(_backupMap())));
                      _msg('Backup code copied!');
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy Backup Code'),
                  ),
                  const Divider(height: 24),
                  TextField(
                    controller: ctrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Paste backup JSON here...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      if (ctrl.text.trim().isEmpty ||
                          !await _confirm('Restore backup?',
                              'This replaces ALL current data.')) {
                        return;
                      }
                      if (_importJson(ctrl.text.trim()) && mounted) {
                        Navigator.pop(ctx);
                      }
                    },
                    icon: const Icon(Icons.settings_backup_restore),
                    label: const Text('Restore Data Now'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'))
          ],
        ),
      ),
    );
  }

  Widget _floorCard(String fl) {
    final fr = _rooms.where((r) => r.floor == fl).toList(),
        ids = fr.map((r) => r.id).toSet();
    final occ = _tenants
            .where((t) => t.occupiesBedIn(_mKey) && ids.contains(t.roomId))
            .length,
        beds = fr.fold(0, (a, r) => a + r.totalBeds);
    return _card(
      ListTile(
        leading: _iconBox(
            Icons.apartment, Colors.blue.shade700, Colors.blue.shade50),
        title: Text(fl, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${fr.length} Rooms • $occ/$beds beds occupied'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() {
          _selectedFloor = fl;
          _tab = 'rooms';
        }),
      ),
      r: 16,
      mb: 12,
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
    return _card(
      ListTile(
        dense: true,
        isThreeLine: true,
        leading: _iconBox(ic, c.shade700, c.shade50, pad: 8, size: 20),
        title: Text(l.title,
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 13, color: c.shade700)),
        subtitle: Text('${l.subtitle}\n${l.time}',
            style: const TextStyle(fontSize: 11, height: 1.3)),
      ),
      mb: 8,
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
            onPressed: _showPartnerDialog,
            icon: const Icon(Icons.handshake_outlined, color: _purple),
          ),
          IconButton(
            onPressed: _showLockDialog,
            icon: Icon(
              _lockEnabled ? Icons.lock_outline : Icons.lock_open_outlined,
              color: _lockEnabled ? Colors.blue.shade800 : null,
            ),
          ),
          IconButton(
              onPressed: _showReportDialog,
              icon: const Icon(Icons.assessment_outlined),
              tooltip: 'Report'),
          IconButton(
              onPressed: _showBackupDialog,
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
                        onEdit: () => _showExpenseDialog(exp: e),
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
                            onEditRoom: () => _showRoomDialog(room: room),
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
                  _tab == 'expenses' ? _showExpenseDialog() : _showRoomDialog(),
              icon: const Icon(Icons.add),
              label: Text(
                _tab == 'expenses' ? 'Add expense' : 'Add room',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
    );
  }
}
