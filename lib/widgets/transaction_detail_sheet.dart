import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../utils/show_receipt_modal.dart';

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

  DateTime _parseDateTime(Map<String, dynamic> tx) {
    final raw = tx['approvedAt'] ??
        tx['updatedAt'] ??
        tx['respondedAt'] ??
        tx['createdAt'] ??
        tx['timestamp'] ??
        tx['date'];
    if (raw is DateTime) return raw.toLocal();
    if (raw != null && raw.toString().trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.toString().trim());
      if (parsed != null) return parsed.toLocal();
    }
    return DateTime.now();
  }

  String _cleanText(dynamic val) {
    if (val == null) return '';
    final str = val.toString().trim();
    if (str.isEmpty || str.toLowerCase() == 'null') return '';
    return str;
  }

  String _firstValid(List<dynamic> candidates, {List<String> ignore = const []}) {
    final lowerIgnore = ignore.map((e) => e.toLowerCase()).toSet();
    for (final c in candidates) {
      final s = _cleanText(c);
      if (s.isNotEmpty && !lowerIgnore.contains(s.toLowerCase())) {
        return s;
      }
    }
    return '';
  }

  void _showFullScreenReceipt(
    BuildContext context, {
    Uint8List? bytes,
    String? imageUrl,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.5,
              maxScale: 4.0,
              child: Center(
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.contain)
                    : Image.network(
                        imageUrl ?? '',
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Unable to load receipt image',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleReject(BuildContext context, {bool isHandover = false}) async {
    final reasonController = TextEditingController();
    final enteredReason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isHandover ? 'Decline Handover' : 'Decline Transaction',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isHandover
                  ? 'Please provide a reason for declining this handover:'
                  : 'Please provide a reason for declining this transaction:',
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 3,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g., Incorrect amount or unclear receipt',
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
          final txId = _cleanText(widget.transaction['id']);
          if (txId.isNotEmpty) {
            final app = context.read<AppState>();
            final messenger = ScaffoldMessenger.of(context);
            final ok = await app.rejectMovement(
              txId,
              enteredReason.isNotEmpty ? enteredReason : 'Declined by manager',
            );
            if (!mounted) return;
            Navigator.of(this.context).pop();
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
        final txId = _cleanText(widget.transaction['id']);
        if (txId.isNotEmpty) {
          final app = context.read<AppState>();
          final messenger = ScaffoldMessenger.of(context);
          final ok = await app.approveMovement(txId);
          if (!mounted) return;
          Navigator.of(this.context).pop();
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
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.transaction;
    final meta = tx['metadata'] is Map ? tx['metadata'] as Map : const {};
    final appUser = context.watch<AppState>().currentUser;
    final loggedInUserName = _cleanText(appUser?.name);

    final amount = double.tryParse((tx['amount'] ?? 0).toString()) ?? 0.0;
    final fee = double.tryParse((tx['fee'] ?? 0).toString()) ?? 0.0;

    final rawType = _cleanText(tx['type']).toUpperCase();
    final rawTitle = _cleanText(tx['title']);
    final rawVoucher = _firstValid([
      tx['voucherNumber'],
      tx['receiptNo'],
      tx['referenceCode'],
      meta['voucherNumber'],
      meta['receiptNo'],
    ]);

    final bool isHandover = rawType.contains('HANDOVER') ||
        rawType == 'CUSTODY_TRANSFER' ||
        rawTitle.toLowerCase().contains('handover') ||
        rawVoucher.toUpperCase().startsWith('HND-');

    final voucherId = rawVoucher.isNotEmpty
        ? (rawVoucher.startsWith('#') ? rawVoucher : '#$rawVoucher')
        : (isHandover ? '#HND-TRANSFER' : '#TRX-RECORD');

    final parsedDate = _parseDateTime(tx);
    final formattedDate = DateFormat('MMM d, yyyy • h:mm a').format(parsedDate);

    // Rejection / Decline Reason
    final reasonText = _firstValid([
      tx['declineReason'],
      tx['rejectionReason'],
      tx['reason'],
      meta['declineReason'],
      meta['rejectionReason'],
      meta['reason'],
    ]);

    // Status resolution (checks approvalStatus as well as status, type, and reason)
    final rawStatus = _cleanText(tx['status']).toUpperCase();
    final rawApprovalStatus = _cleanText(tx['approvalStatus']).toUpperCase();
    String statusLabel;
    Color statusColor;
    bool isRejectedOrDeclined = false;

    if (widget.isPending || rawStatus == 'PENDING' || rawApprovalStatus == 'PENDING') {
      statusLabel = 'Pending';
      statusColor = const Color(0xFFD97706);
    } else if (rawApprovalStatus == 'REJECTED' ||
        rawStatus == 'REJECTED' ||
        rawType == 'MOVEMENT_REJECTED' ||
        rawTitle.toLowerCase().contains('rejected') ||
        (!isHandover && reasonText.isNotEmpty && rawApprovalStatus != 'APPROVED')) {
      statusLabel = 'Rejected';
      statusColor = const Color(0xFFEF4444);
      isRejectedOrDeclined = true;
    } else if (rawStatus == 'DECLINED' ||
        rawStatus == 'CANCELLED' ||
        rawType == 'HANDOVER_DECLINED' ||
        rawTitle.toLowerCase().contains('declined')) {
      statusLabel = 'Declined';
      statusColor = const Color(0xFFEF4444);
      isRejectedOrDeclined = true;
    } else if (rawStatus == 'CONFIRMED' ||
        rawStatus == 'ACCEPTED' ||
        rawType == 'HANDOVER_ACCEPTED' ||
        rawTitle.toLowerCase().contains('accepted')) {
      statusLabel = 'Accepted';
      statusColor = const Color(0xFF10B981);
    } else {
      statusLabel = 'Approved';
      statusColor = const Color(0xFF10B981);
    }

    // Actor resolution (never 'Recipient' or 'Account User')
    const invalidNames = ['recipient', 'sender', 'staff', 'account user', 'system', 'user'];
    final collectorMap = tx['collector'] is Map ? tx['collector'] as Map : const {};
    final userMap = tx['user'] is Map ? tx['user'] as Map : const {};
    final fromCustodianMap = tx['fromCustodian'] is Map ? tx['fromCustodian'] as Map : const {};
    final toCustodianMap = tx['toCustodian'] is Map ? tx['toCustodian'] as Map : const {};

    String senderName = _firstValid([
      tx['senderName'],
      tx['fromUserName'],
      tx['fromCustodianName'],
      fromCustodianMap['linkedUser'] is Map ? fromCustodianMap['linkedUser']['name'] : null,
      fromCustodianMap['name'],
      meta['senderName'],
    ], ignore: invalidNames);

    String recipientName = _firstValid([
      tx['recipientName'],
      tx['toUserName'],
      tx['toCustodianName'],
      toCustodianMap['linkedUser'] is Map ? toCustodianMap['linkedUser']['name'] : null,
      toCustodianMap['name'],
      tx['declinedBy'],
      tx['acceptedBy'],
      meta['recipientName'],
      meta['receiverName'],
    ], ignore: invalidNames);

    final submitterName = _firstValid([
      collectorMap['name'],
      userMap['name'],
      tx['userName'],
      tx['submittedBy'],
      tx['submittedByName'],
      tx['createdByName'],
      tx['actorName'],
      tx['memberName'],
      loggedInUserName,
    ], ignore: invalidNames);

    if (isHandover) {
      if (senderName.isEmpty &&
          loggedInUserName.isNotEmpty &&
          recipientName.toLowerCase() != loggedInUserName.toLowerCase()) {
        senderName = loggedInUserName;
      }
      if (recipientName.isEmpty &&
          loggedInUserName.isNotEmpty &&
          senderName.toLowerCase() != loggedInUserName.toLowerCase()) {
        recipientName = loggedInUserName;
      }
    }

    final actorLabel = isHandover ? 'Handover By:' : 'Transaction By:';
    final actorValue = isHandover
        ? 'From ${senderName.isNotEmpty ? senderName : loggedInUserName} to ${recipientName.isNotEmpty ? recipientName : loggedInUserName}'
        : (submitterName.isNotEmpty ? submitterName : loggedInUserName);

    final paymentMethod = _firstValid([
      tx['paymentMethod'],
      tx['channel'],
      meta['paymentMethod'],
      meta['channel'],
    ], ignore: const []) .isNotEmpty
        ? _firstValid([
            tx['paymentMethod'],
            tx['channel'],
            meta['paymentMethod'],
            meta['channel'],
          ])
        : 'Physical Cash';

    final segmentMap = tx['segment'] is Map ? tx['segment'] as Map : const {};
    final categoryMap = tx['category'] is Map ? tx['category'] as Map : const {};
    final category = _firstValid([
      segmentMap['name'],
      categoryMap['name'],
      tx['segmentName'],
      tx['categoryName'],
    ]);

    // Project / Concern Ledger ONLY (never 'Main Wallet')
    final ledgerMap = tx['ledger'] is Map ? tx['ledger'] as Map : const {};
    final concernMap = tx['concern'] is Map ? tx['concern'] as Map : const {};
    final ledger = _firstValid([
      ledgerMap['name'],
      tx['ledgerName'],
      concernMap['name'],
      tx['concernName'],
      tx['projectName'],
    ], ignore: const ['main wallet']);

    final walletName = _firstValid([
      tx['walletName'],
      tx['wallet'] is Map ? tx['wallet']['name'] : null,
      paymentMethod,
    ]);

    final note = _firstValid([
      tx['note'],
      tx['description'],
      meta['note'],
    ]);

    // Receipt Attachment resolution
    final rawReceipt = _firstValid([
      tx['receiptUrl'],
      tx['photoUrl'],
      meta['receiptUrl'],
      meta['photoUrl'],
    ]);
    final resolvedReceiptUrl = _resolveReceiptUrl(rawReceipt);
    final receiptBytes = _parseReceiptBytes(resolvedReceiptUrl);
    final hasAttachment = receiptBytes != null || resolvedReceiptUrl.isNotEmpty;

    // Direction for receipt modal
    final direction = _cleanText(tx['direction']).toUpperCase();
    final isInflow = direction == 'IN' || direction == 'INFLOW';
    final receiptType = isHandover
        ? (isInflow ? 'Handover Received' : 'Handover Sent')
        : (isInflow ? 'Inflow' : 'Outflow');

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        left: 20,
        right: 20,
        top: 16,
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
            const SizedBox(height: 18),
            // Top Header: Amount + Voucher ID on Left, Date on Right
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '৳ ${amount.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        voucherId,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    formattedDate,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 28, color: Color(0xFFE2E8F0)),

            // Structured Detail Rows
            _buildDetailRow(
              isHandover ? 'Handover:' : 'Transaction:',
              statusLabel,
              valueColor: statusColor,
            ),
            if (isRejectedOrDeclined)
              _buildDetailRow(
                'Reason:',
                reasonText.isNotEmpty ? reasonText : 'No reason provided',
                valueColor: const Color(0xFFEF4444),
              ),
            _buildDetailRow(actorLabel, actorValue),
            _buildDetailRow('Payment Method:', paymentMethod),
            if (category.isNotEmpty) _buildDetailRow('Category:', category),
            if (ledger.isNotEmpty) _buildDetailRow('Ledger:', ledger),
            _buildDetailRow('Note:', note.isNotEmpty ? note : '—'),

            const SizedBox(height: 20),

            // Attachment Header + Generate Receipt Link
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Attachment',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    final cleanReceiptNo = voucherId.startsWith('#')
                        ? voucherId.substring(1)
                        : voucherId;
                    showReceiptModal(
                      context,
                      receiptNo: cleanReceiptNo,
                      date: parsedDate,
                      type: receiptType,
                      categoryOrRecipient: isHandover
                          ? (isInflow ? senderName : recipientName)
                          : (category.isNotEmpty ? category : receiptType),
                      wallet: walletName,
                      method: paymentMethod,
                      note: note.isNotEmpty ? note : receiptType,
                      amount: amount,
                      fee: fee,
                      companyName: _firstValid([
                        tx['companyName'],
                        concernMap['name'],
                        tx['concernName'],
                      ]).isNotEmpty
                          ? _firstValid([
                              tx['companyName'],
                              concernMap['name'],
                              tx['concernName'],
                            ])
                          : null,
                    );
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.receipt_long_rounded,
                          size: 16,
                          color: Color(0xFF2563EB),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Generate Receipt',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2563EB),
                            decoration: TextDecoration.underline,
                            decorationColor: Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Attachment Preview Container
            GestureDetector(
              onTap: hasAttachment
                  ? () => _showFullScreenReceipt(
                        context,
                        bytes: receiptBytes,
                        imageUrl: resolvedReceiptUrl,
                      )
                  : null,
              child: Container(
                width: double.infinity,
                height: 200,
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                clipBehavior: Clip.antiAlias,
                child: hasAttachment
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          receiptBytes != null
                              ? Image.memory(receiptBytes, fit: BoxFit.contain)
                              : Image.network(
                                  resolvedReceiptUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Center(
                                    child: Text(
                                      'Unable to load attachment preview',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.zoom_in_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Tap to zoom',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      )
                    : const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.receipt_outlined,
                            size: 32,
                            color: Color(0xFF94A3B8),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'No attachment provided',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
              ),
            ),

            // Pending Action Buttons (Decline / Accept or Approve)
            if (widget.isPending) ...[
              const SizedBox(height: 20),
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
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () =>
                            _handleReject(context, isHandover: isHandover),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text(
                          'Decline',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          elevation: 0,
                        ),
                        onPressed: () => _handleApprove(context),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          isHandover ? 'Accept' : 'Approve',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, {Color? valueColor}) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                color: valueColor ?? const Color(0xFF0F172A),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}