import 'package:flutter/material.dart';

import '../models/service_request.dart';

String hiringStatusLabel(HiringStatus status) => switch (status) {
  HiringStatus.open => 'Open',
  HiringStatus.partiallyFilled => 'Partially filled',
  HiringStatus.fullyStaffed => 'Fully staffed',
  HiringStatus.closed => 'Closed',
};

/// A read-only, backward-compatible view of a request's staffing metadata.
/// [ServiceRequest] supplies one-worker defaults for requests created before
/// staffing fields existed.
class StaffingSummary extends StatelessWidget {
  const StaffingSummary({
    super.key,
    required this.request,
    this.compact = false,
  });

  final ServiceRequest request;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final required = request.requiredWorkers;
    final accepted = request.acceptedWorkersCount;
    final remaining = request.remainingWorkerPositions;
    final status = request.resolvedHiringStatus;
    final colors = Theme.of(context).colorScheme;
    final statusColor = switch (status) {
      HiringStatus.open => colors.primary,
      HiringStatus.partiallyFilled => colors.tertiary,
      HiringStatus.fullyStaffed => colors.secondary,
      HiringStatus.closed => colors.outline,
    };
    final statusLabel = hiringStatusLabel(status);
    final summary = accepted == 0
        ? '$required ${required == 1 ? 'worker' : 'workers'} needed'
        : '$accepted of $required positions filled';

    if (compact) {
      return Semantics(
        label: '$summary. $statusLabel.',
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.groups_outlined, size: 16, color: statusColor),
              Text(summary, style: Theme.of(context).textTheme.bodySmall),
              _StatusBadge(label: statusLabel, color: statusColor),
            ],
          ),
        ),
      );
    }

    return Semantics(
      label:
          'Staffing. Workers needed: $required. Workers accepted: $accepted. Remaining: $remaining. $statusLabel.',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: 0.32),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.groups_outlined),
                const SizedBox(width: 8),
                Text(
                  'Staffing',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                _StatusBadge(label: statusLabel, color: statusColor),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _StaffingMetric(
                    label: 'Workers needed',
                    value: '$required',
                  ),
                ),
                Expanded(
                  child: _StaffingMetric(label: 'Accepted', value: '$accepted'),
                ),
                Expanded(
                  child: _StaffingMetric(
                    label: 'Remaining',
                    value: '$remaining',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StaffingMetric extends StatelessWidget {
  const _StaffingMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 2),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
