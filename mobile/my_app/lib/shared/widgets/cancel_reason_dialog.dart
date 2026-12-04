import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Reasons a client gives when cancelling a job post. Must match the
/// `cancelReason` list in firestore.rules.
const clientCancelReasons = [
  'Found another worker',
  'Schedule changed',
  'No longer needed',
  'Price/budget issue',
  'Worker not responding',
  'Other',
];

/// Reasons a worker gives when withdrawing an application. Must match the
/// `withdrawReason` list in firestore.rules.
const workerWithdrawReasons = [
  'Schedule conflict',
  'Location too far',
  'Price too low',
  'Accepted another job',
  'Personal reasons',
  'Other',
];

const cancelNoteMaxLength = 300;

class CancelReason {
  const CancelReason({required this.reason, this.note = ''});

  final String reason;
  final String note;
}

/// Asks for a reason (and optional note) before a cancellation. Returns null
/// when the user backs out.
Future<CancelReason?> showCancelReasonDialog(
  BuildContext context, {
  required String title,
  required String message,
  required List<String> reasons,
  required String confirmLabel,
  IconData icon = Icons.event_busy_outlined,
}) => showDialog<CancelReason>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _CancelReasonDialog(
    title: title,
    message: message,
    reasons: reasons,
    confirmLabel: confirmLabel,
    icon: icon,
  ),
);

class _CancelReasonDialog extends StatefulWidget {
  const _CancelReasonDialog({
    required this.title,
    required this.message,
    required this.reasons,
    required this.confirmLabel,
    required this.icon,
  });

  final String title;
  final String message;
  final List<String> reasons;
  final String confirmLabel;
  final IconData icon;

  @override
  State<_CancelReasonDialog> createState() => _CancelReasonDialogState();
}

class _CancelReasonDialogState extends State<_CancelReasonDialog> {
  final _note = TextEditingController();
  String? _reason;

  @override
  void initState() {
    super.initState();
    _note.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  // "Other" needs a short explanation; every other reason stands on its own.
  bool get _valid =>
      _reason != null && (_reason != 'Other' || _note.text.trim().length >= 3);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF2C2C2C) : Colors.white;
    final text = dark ? const Color(0xFFF3F3F3) : AppTheme.ink;
    final muted = dark ? const Color(0xFFB8B8B8) : AppTheme.muted;
    return AlertDialog(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      icon: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppTheme.softYellow,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Icon(widget.icon, color: AppTheme.ink, size: 28),
        ),
      ),
      title: Text(
        widget.title,
        textAlign: TextAlign.center,
        style: TextStyle(color: text, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.message,
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, height: 1.4),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: const ValueKey('cancel-reason-dropdown'),
              initialValue: _reason,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Reason',
                border: OutlineInputBorder(),
              ),
              items: widget.reasons
                  .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                  .toList(growable: false),
              onChanged: (value) => setState(() => _reason = value),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('cancel-reason-note'),
              controller: _note,
              minLines: 2,
              maxLines: 4,
              maxLength: cancelNoteMaxLength,
              decoration: InputDecoration(
                labelText: _reason == 'Other'
                    ? 'Tell us why (required)'
                    : 'Add a note (optional)',
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Keep it'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const ValueKey('cancel-reason-confirm'),
                onPressed: _valid
                    ? () => Navigator.pop(
                        context,
                        CancelReason(reason: _reason!, note: _note.text.trim()),
                      )
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.ink,
                  foregroundColor: Colors.white,
                ),
                child: Text(widget.confirmLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
