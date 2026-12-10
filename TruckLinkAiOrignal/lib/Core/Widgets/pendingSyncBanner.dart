import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Services/pendingOrderSyncService.dart';

/// Shows shipment requests that are saved on this device but not yet stored
/// in Firebase ("Pending Sync"). Hidden when the queue is empty.
class PendingSyncBanner extends StatefulWidget {
  const PendingSyncBanner({super.key});

  @override
  State<PendingSyncBanner> createState() => _PendingSyncBannerState();
}

class _PendingSyncBannerState extends State<PendingSyncBanner> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    final report = await PendingOrderSyncService.instance.syncNow(force: true);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(report.synced > 0
          ? '${report.synced} request(s) sent successfully.'
          : 'Still waiting for the server. We will keep retrying automatically.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<PendingOrderOperation>>(
      valueListenable: PendingOrderSyncService.instance.pending,
      builder: (context, ops, _) {
        if (ops.isEmpty) return const SizedBox.shrink();
        final pendingOps = ops.where((o) => o.status == 'pending').toList();
        final failedOps = ops.where((o) => o.status == 'failed').toList();
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.12),
            border: Border.all(color: Colors.orange.withValues(alpha: 0.5)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.cloud_upload_outlined, color: Colors.orange, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pendingOps.isNotEmpty
                          ? 'Pending Sync: ${pendingOps.length} request(s) saved on this device, not sent yet'
                          : 'Some requests could not be sent',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (pendingOps.isNotEmpty)
                    TextButton(
                      onPressed: _busy ? null : _retry,
                      child: Text(_busy ? 'Trying…' : 'Retry now'),
                    ),
                ],
              ),
              for (final op in pendingOps)
                Text(
                  '• ${op.data['pickupCity'] ?? ''} → ${op.data['dropCity'] ?? ''} '
                  '(${op.data['vehicleType'] ?? ''}) — next try ${TimeOfDay.fromDateTime(op.nextAttemptAt).format(context)}',
                  style: const TextStyle(fontSize: 12),
                ),
              for (final op in failedOps)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '• ${op.data['pickupCity'] ?? ''} → ${op.data['dropCity'] ?? ''}: rejected by the server '
                        '(${op.lastError ?? 'error'}). Please create it again.',
                        style: const TextStyle(fontSize: 12, color: Colors.redAccent),
                      ),
                    ),
                    TextButton(
                      onPressed: () => PendingOrderSyncService.instance.discard(op.orderId),
                      child: const Text('Dismiss'),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
