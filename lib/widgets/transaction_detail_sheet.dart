import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';


class TransactionDetailSheet extends StatefulWidget {
  final Map<String, dynamic> transaction;
  final bool isPending;
  final VoidCallback? onApprove;
  final void Function(String reason)? onReject;

  const TransactionDetailSheet({
    super.key,
    required this.transaction,
    this.isPending = false,
    this.onApprove,
    this.onReject,
  });

  @override
  State<TransactionDetailSheet> createState() => _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends State<TransactionDetailSheet> {
  bool _isActionInProgress = false;

  String _resolveReceiptUrl(String rawUrl, {String? runtimeBaseUrl}) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('data:image') ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return trimmed;
    }
    // Extract scheme + host + port (e.g., http://localhost:3000)
    final base = (runtimeBaseUrl != null && runtimeBaseUrl.trim().isNotEmpty)
        ? runtimeBaseUrl.trim()
        : AppState.defaultApiUrl;
    final apiUri = Uri.parse(base);
    final origin =
        '${apiUri.scheme}://${apiUri.host}${apiUri.hasPort ? ':${apiUri.port}' : ''}';
    final normalizedPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$origin$normalizedPath';
  }

  Uint8List? _parseReceiptBytes(String url) {
    if (url.startsWith('data:image')) {
      try {
        final commaIdx = url.indexOf(',');
        if (commaIdx != -1) {
          final rawBase64 = url.substring(commaIdx + 1);
          final sanitized = rawBase64.replaceAll(RegExp(r'\s+'), '');
          return base64Decode(sanitized);
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _handleReject(BuildContext context) async {
    final reasonController = TextEditingController();
    final enteredReason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Decline Transaction',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Please provide a reason for declining this transaction:',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 3,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g., Incomplete receipt or incorrect amount',
                hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
                ),
                contentPadding: const EdgeInsets.all(12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              Navigator.pop(ctx, reasonController.text.trim());
            },
            child: const Text('Confirm Decline'),
          ),
        ],
      ),
    );

    if (enteredReason != null && mounted) {
      setState(() => _isActionInProgress = true);
      try {
        if (widget.onReject != null) {
          widget.onReject!(enteredReason);
        } else {
          final txId = widget.transaction['id']?.toString() ?? '';
          if (txId.isNotEmpty) {
            final app = context.read<AppState>();
            final messenger = ScaffoldMessenger.of(context);
            final ok = await app.rejectMovement(
              txId,
              enteredReason.isNotEmpty ? enteredReason : 'Declined by manager',
            );
            if (context.mounted) {
              Navigator.pop(context);
              if (ok) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Transaction declined'),
                    backgroundColor: Color(0xFFEF4444),
                  ),
                );
              } else {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Failed to decline transaction')),
                );
              }
            }
          }
        }
      } finally {
        if (mounted) setState(() => _isActionInProgress = false);
      }
    }
  }

  Future<void> _handleApprove(BuildContext context) async {
    setState(() => _isActionInProgress = true);
    try {
      if (widget.onApprove != null) {
        widget.onApprove!();
      } else {
        final txId = widget.transaction['id']?.toString() ?? '';
        if (txId.isNotEmpty) {
          final app = context.read<AppState>();
          final messenger = ScaffoldMessenger.of(context);
          final ok = await app.approveMovement(txId);
          if (context.mounted) {
            Navigator.pop(context);
            if (ok) {
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('Transaction approved successfully'),
                  backgroundColor: Color(0xFF10B981),
                ),
              );
            } else {
              messenger.showSnackBar(
                const SnackBar(content: Text('Failed to approve transaction')),
              );
            }
          }
        }
      }
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final transaction = widget.transaction;
    final amount = double.tryParse((transaction['amount'] ?? 0).toString()) ?? 0.0;
    final direction = (transaction['direction'] ?? '').toString().toLowerCase();
    final isInflow = direction == 'in' || direction == 'inflow';
    final title = transaction['title']?.toString() ??
        transaction['segmentName']?.toString() ??
        transaction['segment']?['name']?.toString() ??
        transaction['category']?['name']?.toString() ??
        transaction['ledgerName']?.toString() ??
        'Transaction';
    final concern = transaction['companyName']?.toString() ??
        transaction['concernName']?.toString() ??
        transaction['concern']?.toString() ??
        transaction['ledger']?['company']?['name']?.toString() ??
        '';
    final ledger = transaction['ledgerName']?.toString() ??
        transaction['ledger']?['name']?.toString() ??
        'General';
    final segment = transaction['segmentName']?.toString() ??
        transaction['segment']?['name']?.toString() ??
        transaction['category']?['name']?.toString() ??
        'General';
    final member = transaction['userName']?.toString() ??
        transaction['actorName']?.toString() ??
        transaction['collector']?['name']?.toString() ??
        transaction['collector']?['handle']?.toString() ??
        transaction['collectorHandle']?.toString() ??
        'Staff';
    final paymentMethod = transaction['paymentMethod']?.toString() ??
        transaction['walletName']?.toString() ??
        transaction['wallet']?['name']?.toString() ??
        transaction['channel']?.toString() ??
        'Cash';
    final rawDate = transaction['createdAt']?.toString() ??
        transaction['occurredAt']?.toString() ??
        transaction['date']?.toString() ??
        '';
    final parsedDate = DateTime.tryParse(rawDate);
    final dateTime = parsedDate != null
        ? DateFormat('MMM d, yyyy • h:mm a').format(parsedDate.toLocal())
        : rawDate;
    final note = transaction['notes']?.toString() ??
        transaction['note']?.toString() ??
        transaction['description']?.toString() ??
        transaction['metadata']?['notes']?.toString() ??
        '';
    final receiptNo = (transaction['receiptNo'] ??
            transaction['voucherNumber'] ??
            transaction['metadata']?['voucherNumber'] ??
            '')
        .toString()
        .trim();

    final status = (transaction['approvalStatus'] ??
            (widget.isPending ? 'pending' : 'approved'))
        .toString()
        .toLowerCase();
    final isPendingApproval = widget.isPending || status == 'pending';
    String? activeBaseUrl;
    try {
      activeBaseUrl = context.read<AppState>().apiBaseUrl;
    } catch (_) {
      activeBaseUrl = AppState.activeInstance?.apiBaseUrl;
    }

    final rawReceiptUrl = transaction['receiptUrl']?.toString() ??
        transaction['photoUrl']?.toString() ??
        transaction['metadata']?['receiptUrl']?.toString() ??
        transaction['metadata']?['photoUrl']?.toString() ??
        '';
    final receiptUrl = _resolveReceiptUrl(rawReceiptUrl, runtimeBaseUrl: activeBaseUrl);

    final receiptBytes = _parseReceiptBytes(receiptUrl);

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        left: 20,
        right: 20,
        top: 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '৳ ${amount.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: isInflow ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: isInflow ? const Color(0xFFD1FAE5) : const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        isInflow ? 'INFLOW' : 'OUTFLOW',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isInflow ? const Color(0xFF059669) : const Color(0xFFDC2626),
                        ),
                      ),
                    ),
                    if (isPendingApproval) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Text(
                          'PENDING REVIEW',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(color: Color(0xFFE2E8F0), height: 1),
            const SizedBox(height: 16),
            if (receiptNo.isNotEmpty)
              _buildDetailRow(Icons.confirmation_number_outlined, 'Receipt / Voucher #', receiptNo),
            _buildDetailRow(Icons.business_rounded, 'Concern', concern),
            _buildDetailRow(Icons.account_balance_wallet_rounded, 'Ledger', ledger),
            _buildDetailRow(Icons.folder_open_rounded, 'Category', segment),
            _buildDetailRow(Icons.person_rounded, 'Submitter', member),
            _buildDetailRow(Icons.payment_rounded, 'Payment Method', paymentMethod),
            _buildDetailRow(Icons.calendar_today_rounded, 'Date & Time', dateTime),
            if (note.isNotEmpty) _buildDetailRow(Icons.note_rounded, 'Notes', note),
            const SizedBox(height: 20),
            const Text(
              'Receipt / Cash Memo',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 8),
            receiptUrl.isNotEmpty
                ? InkWell(
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (ctx) => Dialog(
                          backgroundColor: Colors.black,
                          insetPadding: EdgeInsets.zero,
                          child: Stack(
                            children: [
                              Center(
                                child: InteractiveViewer(
                                  minScale: 0.5,
                                  maxScale: 4.0,
                                  child: receiptBytes != null
                                      ? Image.memory(receiptBytes, fit: BoxFit.contain)
                                      : Image.network(
                                          receiptUrl,
                                          fit: BoxFit.contain,
                                          errorBuilder: (context, error, stackTrace) {
                                            debugPrint('Receipt load failed for $receiptUrl: $error');
                                            return const Center(
                                              child: Text('Failed to load receipt image', style: TextStyle(color: Colors.white, fontSize: 13)),
                                            );
                                          },
                                        ),
                                ),
                              ),
                              Positioned(
                                top: 40,
                                right: 20,
                                child: IconButton(
                                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                                  onPressed: () => Navigator.pop(ctx),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        height: 160,
                        width: double.infinity,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF1F5F9),
                        ),
                        child: receiptBytes != null
                            ? Image.memory(receiptBytes, fit: BoxFit.cover)
                            : Image.network(
                                receiptUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) {
                                  debugPrint('Receipt load failed for $receiptUrl: $error');
                                  return const Center(
                                    child: Text('Failed to load receipt image', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
                                  );
                                },
                              ),
                      ),
                    ),
                  )
                : Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: const Center(
                      child: Text(
                        'No receipt or cash memo attached',
                        style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                      ),
                    ),
                  ),
            const SizedBox(height: 24),
            if (isPendingApproval) ...[
              if (_isActionInProgress)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: CircularProgressIndicator(),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          side: const BorderSide(color: Color(0xFFEF4444)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () => _handleReject(context),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('Decline', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          elevation: 0,
                        ),
                        onPressed: () => _handleApprove(context),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Approve', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF64748B)),
          const SizedBox(width: 10),
          SizedBox(
            width: 125,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A), fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
