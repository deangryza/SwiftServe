import 'package:cloud_firestore/cloud_firestore.dart';

enum ServiceApplicationStatus {
  pending,
  accepted,
  rejected;

  static ServiceApplicationStatus fromWire(Object? value) => values.firstWhere(
    (status) => status.name == value,
    orElse: () => ServiceApplicationStatus.pending,
  );
}

class ServiceApplication {
  const ServiceApplication({
    required this.workerId,
    required this.workerName,
    required this.requestId,
    required this.clientId,
    required this.status,
    this.appliedAt,
    this.acceptedAt,
    this.withdrawnAt,
    this.cancelledAt,
    this.completedAt,
  });

  final String workerId;
  final String workerName;
  final String requestId;
  final String clientId;
  final ServiceApplicationStatus status;
  final DateTime? appliedAt;
  // Reserved for worker-specific booking lifecycle in Phase 2. They are
  // optional so all existing application documents remain valid.
  final DateTime? acceptedAt;
  final DateTime? withdrawnAt;
  final DateTime? cancelledAt;
  final DateTime? completedAt;

  factory ServiceApplication.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? const <String, dynamic>{};
    return ServiceApplication(
      workerId: (data['workerId'] ?? document.id).toString(),
      workerName: (data['workerName'] ?? 'Worker').toString(),
      requestId: (data['requestId'] ?? '').toString(),
      clientId: (data['clientId'] ?? '').toString(),
      status: ServiceApplicationStatus.fromWire(data['status']),
      appliedAt: (data['appliedAt'] as Timestamp?)?.toDate(),
      acceptedAt: (data['acceptedAt'] as Timestamp?)?.toDate(),
      withdrawnAt: (data['withdrawnAt'] as Timestamp?)?.toDate(),
      cancelledAt: (data['cancelledAt'] as Timestamp?)?.toDate(),
      completedAt: (data['completedAt'] as Timestamp?)?.toDate(),
    );
  }
}
