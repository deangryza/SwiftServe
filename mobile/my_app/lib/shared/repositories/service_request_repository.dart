import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_user.dart';
import '../models/job_location.dart';
import '../models/rider_location.dart';
import '../models/service_application.dart';
import '../models/service_request.dart';
import '../utils/job_location_utils.dart';
import '../utils/errand_location_validation.dart';
import '../utils/profanity_filter.dart';

String conversationIdFor({
  required String clientId,
  required String workerId,
}) => '${clientId}_$workerId';

/// The extra details a client gives when posting an errand.
class ErrandDetails {
  const ErrandDetails({
    required this.dropoff,
    required this.items,
    required this.distanceKm,
    this.itemCostEstimate,
  });

  final JobLocationSelection dropoff;
  final String items;
  final double distanceKm;
  final double? itemCostEstimate;
}

/// The client-editable part of a post, shared by create and update so the
/// two write the same fields.
class _PostDetails {
  _PostDetails({
    required this.title,
    required this.category,
    required this.budget,
    required this.scheduleFrom,
    required this.scheduleTo,
    required this.description,
    required this.modality,
    JobLocationSelection? location,
    ErrandDetails? errand,
  }) : // Online jobs have no physical place, so no pin is stored for them.
       pinned = modality.needsLocation ? location : null,
       errand = modality == JobModality.errand ? errand : null {
    if (modality.needsLocation && location == null) {
      throw ArgumentError.notNull('location');
    }
    if (modality == JobModality.errand && errand == null) {
      throw ArgumentError.notNull('errand');
    }
    if (modality == JobModality.errand) {
      final error = validateErrandLocations(location, errand!.dropoff);
      if (error != null) throw ArgumentError(error);
    }
  }

  final String title;
  final String category;
  final double budget;
  final DateTime scheduleFrom;
  final DateTime scheduleTo;
  final String description;
  final JobModality modality;
  final JobLocationSelection? pinned;
  final ErrandDetails? errand;

  Map<String, dynamic> publicFields() {
    final pinned = this.pinned;
    final errand = this.errand;
    return {
      'title': maskProfanity(title),
      'category': category,
      'budget': budget,
      'schedule': Timestamp.fromDate(scheduleFrom),
      'scheduleFrom': Timestamp.fromDate(scheduleFrom),
      'scheduleTo': Timestamp.fromDate(scheduleTo),
      'modality': modality.name,
      'location': pinned?.areaLabel ?? JobModality.online.label,
      if (pinned != null)
        'areaPosition': roundToPublicArea(pinned.position).toGeoPoint(),
      if (errand != null) ...{
        'dropoffLocation': errand.dropoff.areaLabel,
        'dropoffAreaPosition': roundToPublicArea(
          errand.dropoff.position,
        ).toGeoPoint(),
        'errandItems': maskProfanity(errand.items),
        'distanceKm': errand.distanceKm,
        if (errand.itemCostEstimate != null)
          'itemCostEstimate': errand.itemCostEstimate,
      },
      'description': maskProfanity(description),
    };
  }

  Map<String, dynamic>? privateLocation() {
    final pinned = this.pinned;
    final errand = this.errand;
    if (pinned == null) return null;
    return {
      'position': pinned.position.toGeoPoint(),
      'address': pinned.exactAddress,
      if (errand != null) ...{
        'dropoffPosition': errand.dropoff.position.toGeoPoint(),
        'dropoffAddress': errand.dropoff.exactAddress,
      },
      'createdAt': FieldValue.serverTimestamp(),
    };
  }
}

class ServiceRequestRepository {
  static const maxRequiredWorkers = 20;
  static void validateRequiredWorkers(int requiredWorkers) {
    if (requiredWorkers < 1 || requiredWorkers > maxRequiredWorkers) {
      throw ArgumentError.value(
        requiredWorkers,
        'requiredWorkers',
        'Choose between 1 and $maxRequiredWorkers workers.',
      );
    }
  }

  ServiceRequestRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    DateTime Function()? now,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _authOverride = auth,
       _now = now ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final FirebaseAuth? _authOverride;
  final DateTime Function() _now;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  Future<String> createRequest({
    required String clientId,
    required String clientName,
    required String title,
    required String category,
    required double budget,
    required DateTime scheduleFrom,
    required DateTime scheduleTo,
    required String description,
    required JobModality modality,
    JobLocationSelection? location,
    ErrandDetails? errand,
    String? repostSourceId,
    int requiredWorkers = 1,
  }) async {
    validateRequiredWorkers(requiredWorkers);
    final details = _PostDetails(
      title: title,
      category: category,
      budget: budget,
      scheduleFrom: scheduleFrom,
      scheduleTo: scheduleTo,
      description: description,
      modality: modality,
      location: location,
      errand: errand,
    );
    final requestRef = _firestore.collection('service_requests').doc();
    final fields = <String, dynamic>{
      'clientId': clientId,
      'clientName': clientName,
      ...details.publicFields(),
      'status': ServiceRequestStatus.pending.name,
      'requiredWorkers': requiredWorkers,
      'acceptedWorkersCount': 0,
      'hiringStatus': HiringStatus.open.wireValue,
      'createdAt': FieldValue.serverTimestamp(),
    };
    final privateLocation = details.privateLocation();
    if (repostSourceId != null) {
      final uid = _auth.currentUser?.uid;
      if (uid == null || uid != clientId) {
        throw StateError('Only the owning client can repost this job.');
      }
      await _firestore.runTransaction((transaction) async {
        final source = await transaction.get(
          _firestore.collection('service_requests').doc(repostSourceId),
        );
        final original = source.data();
        if (original == null ||
            original['clientId'] != uid ||
            original['status'] != ServiceRequestStatus.expired.name) {
          throw StateError('Only your expired jobs can be reposted.');
        }
        if (!scheduleFrom.isAfter(DateTime.now()) ||
            scheduleTo.isBefore(scheduleFrom)) {
          throw ArgumentError('Choose a new future service date and time.');
        }
        transaction.set(requestRef, fields);
        if (privateLocation != null) {
          transaction.set(
            requestRef.collection('private').doc('location'),
            privateLocation,
          );
        }
      });
      return requestRef.id;
    }
    final batch = _firestore.batch();
    batch.set(requestRef, fields);
    if (privateLocation != null) {
      batch.set(
        requestRef.collection('private').doc('location'),
        privateLocation,
      );
    }
    await batch.commit();
    return requestRef.id;
  }

  /// Edits a posted job. Only allowed while no worker has been hired.
  Future<void> updateRequest({
    required String requestId,
    required String title,
    required String category,
    required double budget,
    required DateTime scheduleFrom,
    required DateTime scheduleTo,
    required String description,
    required JobModality modality,
    JobLocationSelection? location,
    ErrandDetails? errand,
  }) async {
    final details = _PostDetails(
      title: title,
      category: category,
      budget: budget,
      scheduleFrom: scheduleFrom,
      scheduleTo: scheduleTo,
      description: description,
      modality: modality,
      location: location,
      errand: errand,
    );
    final requestRef = _firestore.collection('service_requests').doc(requestId);
    final latest = await requestRef.get();
    if (latest.data()?['status'] != ServiceRequestStatus.pending.name) {
      throw StateError(
        'A worker has already been hired; this post can no longer be edited.',
      );
    }
    final publicFields = details.publicFields();
    final batch = _firestore.batch();
    batch.update(requestRef, {
      // Clear fields the new work type no longer uses.
      for (final field in _placementFields)
        if (!publicFields.containsKey(field)) field: FieldValue.delete(),
      ...publicFields,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    final locationRef = requestRef.collection('private').doc('location');
    final privateLocation = details.privateLocation();
    if (privateLocation != null) {
      batch.set(locationRef, privateLocation);
    } else {
      batch.delete(locationRef);
    }
    await batch.commit();
  }

  static const _placementFields = [
    'areaPosition',
    'dropoffLocation',
    'dropoffAreaPosition',
    'errandItems',
    'distanceKm',
    'itemCostEstimate',
  ];

  Future<ExactJobLocation?> getExactLocation(String requestId) async {
    final document = await _firestore
        .collection('service_requests')
        .doc(requestId)
        .collection('private')
        .doc('location')
        .get();
    final data = document.data();
    return data == null ? null : ExactJobLocation.fromMap(data);
  }

  Stream<ExactJobLocation?> watchExactLocation(String requestId) => _firestore
      .collection('service_requests')
      .doc(requestId)
      .collection('private')
      .doc('location')
      .snapshots()
      .map((document) {
        final data = document.data();
        return data == null ? null : ExactJobLocation.fromMap(data);
      });

  Stream<List<ServiceRequest>> watchAvailable() {
    if (_auth.currentUser == null) return Stream.value(const []);
    return _firestore
        .collection('service_requests')
        .where('status', isEqualTo: ServiceRequestStatus.pending.name)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(ServiceRequest.fromDocument)
              .where(
                (request) =>
                    request.isAvailableToWorker(_auth.currentUser?.uid),
              )
              .toList(growable: false),
        );
  }

  Stream<List<ServiceRequest>> watchWorkerJobs(String workerId) => _firestore
      .collection('service_requests')
      .where('workerId', isEqualTo: workerId)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map(ServiceRequest.fromDocument)
            .toList(growable: false),
      );

  Stream<ServiceApplication?> watchApplication({
    required String requestId,
    required String workerId,
  }) => _firestore
      .collection('service_requests')
      .doc(requestId)
      .collection('applications')
      .doc(workerId)
      .snapshots()
      .map(
        (document) =>
            document.exists ? ServiceApplication.fromDocument(document) : null,
      );

  Stream<List<ServiceApplication>> watchApplications(String requestId) =>
      _firestore
          .collection('service_requests')
          .doc(requestId)
          .collection('applications')
          .snapshots()
          .map((snapshot) {
            final applications = snapshot.docs
                .map(ServiceApplication.fromDocument)
                .toList(growable: false);
            applications.sort((a, b) {
              final aTime = a.appliedAt;
              final bTime = b.appliedAt;
              if (aTime == null && bTime == null) return 0;
              if (aTime == null) return 1;
              if (bTime == null) return -1;
              return aTime.compareTo(bTime);
            });
            return applications;
          });

  Stream<List<ServiceApplication>> watchWorkerApplications(String workerId) =>
      _firestore
          .collectionGroup('applications')
          .where('workerId', isEqualTo: workerId)
          .snapshots()
          .map((snapshot) {
            final applications = snapshot.docs
                .map(ServiceApplication.fromDocument)
                .toList(growable: false);
            applications.sort((a, b) {
              final aTime = a.appliedAt;
              final bTime = b.appliedAt;
              if (aTime == null && bTime == null) return 0;
              if (aTime == null) return 1;
              if (bTime == null) return -1;
              return bTime.compareTo(aTime);
            });
            return applications;
          });

  Future<ServiceRequest?> getRequest(String requestId) async {
    final document = await _firestore
        .collection('service_requests')
        .doc(requestId)
        .get();
    return document.exists ? ServiceRequest.fromDocument(document) : null;
  }

  Future<void> apply({
    required ServiceRequest request,
    required AppUser worker,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Please sign in to apply for a job.');
    if (worker.id != uid) {
      throw StateError(
        'Your worker profile does not match your signed-in account.',
      );
    }
    final requestRef = _firestore
        .collection('service_requests')
        .doc(request.id);
    final applicationRef = requestRef.collection('applications').doc(uid);
    final notificationRef = _firestore.collection('notifications').doc();

    await _firestore.runTransaction((transaction) async {
      final latestRequest = await transaction.get(requestRef);
      if (_auth.currentUser?.uid != uid) {
        throw StateError('Your session has changed. Please try again.');
      }
      if (!latestRequest.exists) throw StateError('This job no longer exists.');
      final latest = ServiceRequest.fromMap(request.id, latestRequest.data()!);
      if (!latest.hasKnownCreator) {
        throw StateError(
          'This job has no valid creator and cannot accept applications.',
        );
      }
      if (latest.clientId == uid) {
        throw StateError('You cannot apply to your own job.');
      }
      if (worker.role != UserRole.worker ||
          worker.verificationStatus != VerificationStatus.verified) {
        throw StateError('Worker verification is required.');
      }
      if (latestRequest.data()?['status'] != 'pending') {
        throw StateError('This request is no longer accepting applications.');
      }
      final existingApplication = await transaction.get(applicationRef);
      if (existingApplication.exists) {
        throw StateError('You already applied for this request.');
      }
      // Re-evaluate on every transaction retry, using the latest stored schedule.
      // Security rules independently enforce the same boundary with request.time.
      if (latest.applicationDeadlineReached(now: _now())) {
        throw StateError(
          'This job has reached its service start time and no longer accepts applications.',
        );
      }
      transaction.set(applicationRef, {
        'requestId': request.id,
        'clientId': latest.clientId,
        'workerId': uid,
        'workerName': worker.fullName,
        'status': ServiceApplicationStatus.pending.name,
        'appliedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(notificationRef, {
        'recipientId': latest.clientId,
        'senderId': uid,
        'requestId': request.id,
        'type': 'workerApplication',
        'title': 'New worker application',
        'body': '${worker.fullName} applied for ${latest.title}.',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> acceptApplicant({
    required ServiceRequest request,
    required ServiceApplication application,
  }) async {
    final requestRef = _firestore
        .collection('service_requests')
        .doc(request.id);
    final applicationsRef = requestRef.collection('applications');
    final selectedRef = applicationsRef.doc(application.workerId);
    final notificationRef = _firestore.collection('notifications').doc();

    await _firestore.runTransaction((transaction) async {
      final latestRequest = await transaction.get(requestRef);
      final selected = await transaction.get(selectedRef);
      if (!latestRequest.exists) {
        throw StateError('This request no longer exists.');
      }
      final latest = ServiceRequest.fromMap(request.id, latestRequest.data()!);
      if (latest.status != ServiceRequestStatus.pending ||
          latest.remainingWorkerPositions == 0) {
        throw StateError('All worker positions have already been filled.');
      }
      if (!selected.exists ||
          selected.data()?['status'] != ServiceApplicationStatus.pending.name) {
        throw StateError('This application is no longer available.');
      }

      final acceptedWorkersCount = latest.acceptedWorkersCount + 1;
      final fullyStaffed = acceptedWorkersCount >= latest.requiredWorkers;
      final requestUpdate = <String, dynamic>{
        'status': fullyStaffed
            ? ServiceRequestStatus.accepted.name
            : ServiceRequestStatus.pending.name,
        'acceptedWorkersCount': acceptedWorkersCount,
        'hiringStatus': fullyStaffed
            ? HiringStatus.fullyStaffed.wireValue
            : HiringStatus.partiallyFilled.wireValue,
        // Gives the rules a stable link to the application accepted in this
        // transaction; it is not used as a booking or lifecycle field.
        'lastAcceptedWorkerId': application.workerId,
      };
      // Safely bring a pre-staffing request onto the default one-worker
      // schema at the moment its first worker is accepted.
      if (latestRequest.data()?['requiredWorkers'] is! int) {
        requestUpdate['requiredWorkers'] = latest.requiredWorkers;
      }

      // Keep the first accepted worker in the legacy fields. Existing chat,
      // tracking, review and SOS flows continue to use this primary worker.
      if (latest.workerId == null || latest.workerId!.isEmpty) {
        requestUpdate.addAll({
          'workerId': application.workerId,
          'workerName': application.workerName,
          'acceptedAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.update(requestRef, requestUpdate);
      transaction.update(selectedRef, {
        'status': ServiceApplicationStatus.accepted.name,
        'acceptedAt': FieldValue.serverTimestamp(),
        'reviewedAt': FieldValue.serverTimestamp(),
      });

      // A legacy conversation remains available for the primary worker once
      // the request is fully staffed. Extra worker chats are deliberately out
      // of scope for this simple implementation.
      final primaryWorkerId = latest.workerId?.trim().isNotEmpty == true
          ? latest.workerId!
          : application.workerId;
      final primaryWorkerName = latest.workerName?.trim().isNotEmpty == true
          ? latest.workerName!
          : application.workerName;
      if (fullyStaffed) {
        final conversationRef = _firestore
            .collection('conversations')
            .doc(
              conversationIdFor(
                clientId: latest.clientId,
                workerId: primaryWorkerId,
              ),
            );
        transaction.set(conversationRef, {
          'requestId': request.id,
          'participantIds': [latest.clientId, primaryWorkerId],
          'clientId': latest.clientId,
          'clientName': latest.clientName,
          'workerId': primaryWorkerId,
          'workerName': primaryWorkerName,
          'lastMessage': 'Application accepted',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.set(notificationRef, {
        'recipientId': application.workerId,
        'senderId': latest.clientId,
        'requestId': request.id,
        'type': 'applicationAccepted',
        'title': 'Application accepted',
        'body': '${latest.clientName} accepted you for ${latest.title}.',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> accept({
    required ServiceRequest request,
    required String workerId,
    required String workerName,
  }) async {
    final workerRef = _firestore.collection('users').doc(workerId);
    final requestRef = _firestore
        .collection('service_requests')
        .doc(request.id);
    final conversationRef = _firestore
        .collection('conversations')
        .doc(conversationIdFor(clientId: request.clientId, workerId: workerId));
    final notificationRef = _firestore.collection('notifications').doc();

    await _firestore.runTransaction((transaction) async {
      final worker = await transaction.get(workerRef);
      final latestRequest = await transaction.get(requestRef);
      if (worker.data()?['verificationStatus'] != 'verified') {
        throw StateError('Worker verification is required.');
      }
      if (latestRequest.data()?['status'] != 'pending' ||
          latestRequest.data()?['workerId'] != null) {
        throw StateError('This request is no longer available.');
      }
      transaction.update(requestRef, {
        'status': ServiceRequestStatus.accepted.name,
        'workerId': workerId,
        'workerName': workerName,
        'acceptedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(conversationRef, {
        'requestId': request.id,
        'participantIds': [request.clientId, workerId],
        'clientId': request.clientId,
        'clientName': request.clientName,
        'workerId': workerId,
        'workerName': workerName,
        'lastMessage': 'Request accepted',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(notificationRef, {
        'recipientId': request.clientId,
        'senderId': workerId,
        'requestId': request.id,
        'type': 'requestAccepted',
        'title': 'Request accepted',
        'body': '$workerName accepted ${request.title}.',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Writes one in-app notification. Best effort: the job action has already
  /// been saved, so a failed notification must never undo or fail it.
  Future<void> _notify({
    required String recipientId,
    required String senderId,
    required String requestId,
    required String type,
    required String title,
    required String body,
  }) async {
    if (recipientId.isEmpty || recipientId == senderId) return;
    try {
      await _firestore
          .collection('notifications')
          .doc()
          .set(
            _notificationData(
              recipientId: recipientId,
              senderId: senderId,
              requestId: requestId,
              type: type,
              title: title,
              body: body,
            ),
          );
    } catch (_) {}
  }

  Map<String, dynamic> _notificationData({
    required String recipientId,
    required String senderId,
    required String requestId,
    required String type,
    required String title,
    required String body,
  }) => {
    'recipientId': recipientId,
    'senderId': senderId,
    'requestId': requestId,
    'type': type,
    'title': title,
    'body': body,
    'read': false,
    'createdAt': FieldValue.serverTimestamp(),
  };

  Future<void> transition({
    required String requestId,
    required ServiceRequestStatus from,
    required ServiceRequestStatus to,
    required String workerId,
  }) async {
    final reference = _firestore.collection('service_requests').doc(requestId);
    final data = await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      final data = snapshot.data();
      if (data == null ||
          data['workerId'] != workerId ||
          data['status'] != from.name) {
        throw StateError('The request changed before this action completed.');
      }
      transaction.update(reference, {
        'status': to.name,
        '${to.name}At': FieldValue.serverTimestamp(),
        // Starting an errand means the rider is on the way to the pickup.
        if (data['modality'] == JobModality.errand.name &&
            to == ServiceRequestStatus.ongoing)
          'errandStage': ErrandStage.headingToPickup.name,
      });
      return data;
    });

    final isErrand = data['modality'] == JobModality.errand.name;
    final title = (data['title'] ?? 'your job').toString();
    final workerName = (data['workerName'] ?? 'Your worker').toString();
    final (type, heading, body) = switch (to) {
      ServiceRequestStatus.ongoing => (
        'jobStarted',
        isErrand ? 'Errand started' : 'Job started',
        isErrand
            ? '$workerName is heading to the pickup for $title.'
            : '$workerName started $title.',
      ),
      ServiceRequestStatus.completed => (
        'jobCompleted',
        isErrand ? 'Errand delivered' : 'Job completed',
        isErrand
            ? '$workerName delivered $title.'
            : '$workerName marked $title as complete.',
      ),
      _ => (null, '', ''),
    };
    if (type == null) return;
    await _notify(
      recipientId: (data['clientId'] ?? '').toString(),
      senderId: workerId,
      requestId: requestId,
      type: type,
      title: heading,
      body: body,
    );
  }

  /// Cancels a client's booking and lets the assigned worker know.
  Future<void> cancel({
    required ServiceRequest request,
    required String reason,
    String note = '',
  }) async {
    await _firestore.collection('service_requests').doc(request.id).update({
      'status': ServiceRequestStatus.cancelled.name,
      'cancelledAt': FieldValue.serverTimestamp(),
      'cancelReason': reason,
      if (note.trim().isNotEmpty) 'cancelNote': note.trim(),
      'cancelledBy': request.clientId,
    });
    final workerId = request.workerId;
    if (workerId == null || workerId.isEmpty) return;
    await _notify(
      recipientId: workerId,
      senderId: request.clientId,
      requestId: request.id,
      type: 'bookingCancelled',
      title: 'Booking cancelled',
      body: '${request.clientName} cancelled ${request.title}. Reason: $reason',
    );
  }

  /// Withdraws the signed-in worker's pending application and tells the
  /// client. A withdrawn application cannot be re-sent for the same post.
  Future<void> withdrawApplication({
    required ServiceRequest request,
    required String workerId,
    required String workerName,
    required String reason,
    String note = '',
  }) async {
    await _firestore
        .collection('service_requests')
        .doc(request.id)
        .collection('applications')
        .doc(workerId)
        .update({
          'status': ServiceApplicationStatus.withdrawn.name,
          'withdrawnAt': FieldValue.serverTimestamp(),
          'withdrawReason': reason,
          if (note.trim().isNotEmpty) 'withdrawNote': note.trim(),
        });
    await _notify(
      recipientId: request.clientId,
      senderId: workerId,
      requestId: request.id,
      type: 'applicationWithdrawn',
      title: 'Application withdrawn',
      body: '$workerName withdrew from ${request.title}. Reason: $reason',
    );
  }

  /// Moves an ongoing errand one stage forward.
  Future<void> advanceErrandStage({
    required String requestId,
    required ErrandStage from,
    required String workerId,
  }) async {
    final to = from.next;
    if (to == null) {
      throw StateError('Mark the errand as delivered instead.');
    }
    final reference = _firestore.collection('service_requests').doc(requestId);
    final data = await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      final data = snapshot.data();
      if (data == null ||
          data['workerId'] != workerId ||
          data['status'] != ServiceRequestStatus.ongoing.name ||
          data['errandStage'] != from.name) {
        throw StateError('The errand changed before this action completed.');
      }
      transaction.update(reference, {
        'errandStage': to.name,
        '${to.name}At': FieldValue.serverTimestamp(),
      });
      return data;
    });
    await _notify(
      recipientId: (data['clientId'] ?? '').toString(),
      senderId: workerId,
      requestId: requestId,
      type: 'errandStageUpdated',
      title: 'Errand update',
      body: '${data['title'] ?? 'Your errand'}: ${to.label}.',
    );
  }

  DocumentReference<Map<String, dynamic>> _riderLocationRef(String requestId) =>
      _firestore
          .collection('service_requests')
          .doc(requestId)
          .collection('private')
          .doc('rider_location');

  Future<void> publishRiderLocation({
    required String requestId,
    required JobCoordinate position,
    double? heading,
    double? speed,
  }) => _riderLocationRef(requestId).set({
    'position': position.toGeoPoint(),
    'heading': ?heading,
    'speed': ?speed,
    'updatedAt': FieldValue.serverTimestamp(),
  });

  Stream<RiderLocation?> watchRiderLocation(String requestId) =>
      _riderLocationRef(
        requestId,
      ).snapshots().map((document) => RiderLocation.fromMap(document.data()));

  Stream<ServiceRequest?> watchRequest(String requestId) => _firestore
      .collection('service_requests')
      .doc(requestId)
      .snapshots()
      .map(
        (document) =>
            document.exists ? ServiceRequest.fromDocument(document) : null,
      );
}
