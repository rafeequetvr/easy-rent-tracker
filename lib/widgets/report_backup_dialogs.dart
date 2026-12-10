import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/tenant.dart';

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);

class ReportDialog extends StatelessWidget {
  final String monthName;
  final String reportText;
  final List<Tenant> overdueTenants;
  final int Function(Tenant t) getTotalDue;
  final String Function(Tenant t) getSubtitle;
  final void Function(Tenant t) onRemind;
  final VoidCallback onShareCsv;
  final void Function(String msg) onMessage;

  const ReportDialog({
    super.key,
    required this.monthName,
    required this.reportText,
    required this.overdueTenants,
    required this.getTotalDue,
    required this.getSubtitle,
    required this.onRemind,
    required this.onShareCsv,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Report - $monthName'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                reportText,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
              if (overdueTenants.isNotEmpty) ...[
                const Divider(height: 24),
                const Text(
                  'Send rent reminder',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                for (final t in overdueTenants)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${t.name} • ₹${getTotalDue(t)}'),
                    subtitle: Text(getSubtitle(t)),
                    trailing: IconButton(
                      icon: const Icon(Icons.send, color: _green),
                      onPressed: () => onRemind(t),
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
            Clipboard.setData(ClipboardData(text: reportText));
            onMessage('Copied!');
          },
          child: const Text('Copy'),
        ),
        TextButton(onPressed: onShareCsv, child: const Text('CSV')),
        FilledButton(
          onPressed: () => Share.share(reportText),
          child: const Text('Share'),
        ),
      ],
    );
  }
}

class BackupDialog extends StatefulWidget {
  final String appVersion;
  final String partnerName;
  final int roomCount;
  final int tenantCount;
  final int expenseCount;
  final String lastBackup;
  final Future<void> Function() onExportFile;
  final VoidCallback onCopyCode;
  final Future<bool> Function(String rawJson) onRestoreJson;

  const BackupDialog({
    super.key,
    required this.appVersion,
    required this.partnerName,
    required this.roomCount,
    required this.tenantCount,
    required this.expenseCount,
    required this.lastBackup,
    required this.onExportFile,
    required this.onCopyCode,
    required this.onRestoreJson,
  });

  @override
  State<BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<BackupDialog> {
  final _ctrl = TextEditingController();
  late String _backupTime;

  @override
  void initState() {
    super.initState();
    _backupTime = widget.lastBackup;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.cloud_sync_outlined, color: _blue),
          SizedBox(width: 8),
          Text('Backup & Restore'),
        ],
      ),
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
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'App Version: ${widget.appVersion} • Partner: ${widget.partnerName}\nRooms: ${widget.roomCount} | Tenants: ${widget.tenantCount} | Expenses: ${widget.expenseCount}\nLast Backup: $_backupTime',
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () async {
                  await widget.onExportFile();
                  if (mounted) setState(() => _backupTime = 'Just now');
                },
                icon: const Icon(Icons.upload_file),
                label: const Text('Export Backup File (.json)'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () {
                  widget.onCopyCode();
                  setState(() => _backupTime = 'Just now');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy Backup Code'),
              ),
              const Divider(height: 24),
              TextField(
                controller: _ctrl,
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
                  final raw = _ctrl.text.trim();
                  if (raw.isEmpty) return;
                  final ok = await widget.onRestoreJson(raw);
                  if (ok && mounted) Navigator.pop(context);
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
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
