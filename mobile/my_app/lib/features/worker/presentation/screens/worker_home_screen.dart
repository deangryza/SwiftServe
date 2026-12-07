import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/action_confirmation_dialog.dart';
import '../../../../shared/widgets/notification_swipe_actions.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../shared/models/app_user.dart';
import '../../../../shared/utils/role_context.dart';
import '../../../../shared/widgets/role_notification_feed.dart';
import '../../../../shared/models/job_location.dart';
import '../../../../shared/models/service_application.dart';
import '../../../../shared/models/service_request.dart';
import '../../../../shared/utils/service_schedule.dart';
import '../../../../shared/widgets/service_deadline_builder.dart';
import '../../../../shared/repositories/service_request_repository.dart';
import '../../../../shared/repositories/verification_repository.dart';
import '../../../../shared/services/device_location_service.dart';
import '../../../../shared/services/nearby_location_controller.dart';
import '../widgets/worker_nearby_location_panel.dart';
import '../../../../shared/utils/job_location_utils.dart';
import '../../../../shared/widgets/live_profile_avatar.dart';
import '../../../../shared/widgets/account_rating_summary.dart';
import '../../../../shared/widgets/staffing_summary.dart';
import '../../../../shared/widgets/worker_portfolio.dart';
import '../../../../shared/screens/reviews_screen.dart';
import '../../../../shared/screens/swiftserve_settings_screen.dart';
import '../../../client/presentation/screens/client_sections.dart';
import '../../../client/presentation/widgets/conversation_ui.dart';
import '../models/worker_verification_ui_state.dart';
import 'worker_job_details_screen.dart';
import 'worker_search_screen.dart';
import 'worker_verification_screen.dart';

class _WorkerPalette {
  const _WorkerPalette._({
    required this.background,
    required this.surface,
    required this.softSurface,
    required this.text,
    required this.muted,
    required this.segment,
  });

  final Color background;
  final Color surface;
  final Color softSurface;
  final Color text;
  final Color muted;
  final Color segment;

  factory _WorkerPalette.of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _WorkerPalette._(
      background: dark ? const Color(0xFF171717) : const Color(0xFFFFFFFF),
      surface: dark ? const Color(0xFF2C2C2C) : Colors.white,
      softSurface: dark ? const Color(0xFF303030) : AppTheme.softYellow,
      text: dark ? const Color(0xFFF3F3F3) : AppTheme.ink,
      muted: dark ? const Color(0xFFB8B8B8) : AppTheme.muted,
      segment: dark ? const Color(0xFF3A3A3A) : const Color(0xFFE1E1E1),
    );
  }
}

class WorkerHomeScreen extends StatefulWidget {
  const WorkerHomeScreen({super.key, required this.profile});

  final AppUser profile;

  @override
  State<WorkerHomeScreen> createState() => _WorkerHomeScreenState();
}

class _WorkerHomeScreenState extends State<WorkerHomeScreen> {
  final VerificationRepository _verificationRepository =
      VerificationRepository();
  // The selected tab lives in a notifier so switching tabs only rebuilds the
  // body and the nav items, not the Scaffold/bottom bar subtree.
  final ValueNotifier<int> _index = ValueNotifier<int>(0);
  int _tabDirection = 1;
  late Stream<VerificationStatus?> _verificationStream;

  @override
  void initState() {
    super.initState();
    _verificationStream = _verificationRepository.watchStatus(
      widget.profile.id,
    );
  }

  @override
  void didUpdateWidget(covariant WorkerHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id) {
      _verificationStream = _verificationRepository.watchStatus(
        widget.profile.id,
      );
    }
  }

  @override
  void dispose() {
    _index.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    final current = _index.value;
    if (index == current || index < 0 || index > 3) return;
    _tabDirection = index > current ? 1 : -1;
    _index.value = index;
  }

  @override
  Widget build(BuildContext context) => _WorkerTabSwipeRegion(
    currentIndex: () => _index.value,
    onSwipeToIndex: _selectTab,
    child: Scaffold(
      backgroundColor: _WorkerPalette.of(context).background,
      body: StreamBuilder<VerificationStatus?>(
        stream: _verificationStream,
        builder: (context, verificationSnapshot) {
          final verificationState = WorkerVerificationUiState.resolve(
            profileStatus: widget.profile.verificationStatus,
            submissionStatus: verificationSnapshot.data,
          );
          return ValueListenableBuilder<int>(
            valueListenable: _index,
            builder: (context, index, _) {
              final page = switch (index) {
                0 => _WorkerDashboard(
                  worker: widget.profile,
                  verificationState: verificationState,
                ),
                1 => _WorkerJobs(worker: widget.profile),
                2 => _WorkerMessages(
                  worker: widget.profile,
                  onBack: () => _selectTab(0),
                ),
                _ => _WorkerProfile(
                  worker: widget.profile,
                  verificationState: verificationState,
                ),
              };
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                reverseDuration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final childIndex =
                      (child.key as ValueKey<int>?)?.value ?? index;
                  final incoming = childIndex == index;
                  final horizontalOffset = incoming
                      ? _tabDirection * 0.08
                      : _tabDirection * -0.04;
                  return FadeTransition(
                    key: ValueKey('worker-tab-transition-$childIndex'),
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: Offset(horizontalOffset, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(key: ValueKey<int>(index), child: page),
              );
            },
          );
        },
      ),
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: _index,
        builder: (context, index, _) => _WorkerBottomNavigation(
          selectedIndex: index,
          workerId: widget.profile.id,
          onSelected: _selectTab,
        ),
      ),
    ),
  );
}

class _WorkerTabSwipeRegion extends StatefulWidget {
  const _WorkerTabSwipeRegion({
    required this.currentIndex,
    required this.onSwipeToIndex,
    required this.child,
  });

  final ValueGetter<int> currentIndex;
  final ValueChanged<int> onSwipeToIndex;
  final Widget child;

  @override
  State<_WorkerTabSwipeRegion> createState() => _WorkerTabSwipeRegionState();
}

class _WorkerTabSwipeRegionState extends State<_WorkerTabSwipeRegion> {
  static const _distanceThreshold = 54.0;
  static const _velocityThreshold = 500.0;
  double _horizontalDistance = 0;

  void _finishSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final movesForward =
        _horizontalDistance <= -_distanceThreshold ||
        velocity <= -_velocityThreshold;
    final movesBackward =
        _horizontalDistance >= _distanceThreshold ||
        velocity >= _velocityThreshold;
    _horizontalDistance = 0;

    final currentIndex = widget.currentIndex();
    final targetIndex = movesForward
        ? currentIndex + 1
        : movesBackward
        ? currentIndex - 1
        : currentIndex;
    if (targetIndex >= 0 && targetIndex <= 3 && targetIndex != currentIndex) {
      widget.onSwipeToIndex(targetIndex);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: (_) => _horizontalDistance = 0,
    onHorizontalDragUpdate: (details) =>
        _horizontalDistance += details.primaryDelta ?? 0,
    onHorizontalDragCancel: () => _horizontalDistance = 0,
    onHorizontalDragEnd: _finishSwipe,
    child: widget.child,
  );
}

enum WorkerDashboardRequestFilter { recent, nearby, available }

const workerNearbyRadiusMeters = 10000.0;

List<ServiceRequest> filterWorkerDashboardRequests({
  required String workerId,
  required Iterable<ServiceRequest> requests,
  required Iterable<ServiceApplication> applications,
  required WorkerDashboardRequestFilter filter,
  JobCoordinate? workerCurrentPosition,
  DateTime? now,
}) {
  final appliedRequestIds = applications
      .map((application) => application.requestId)
      .toSet();
  final eligible =
      requests
          .where(
            (request) =>
                request.isAvailableToWorker(workerId, now: now) &&
                !appliedRequestIds.contains(request.id),
          )
          .toList()
        ..sort((left, right) {
          final leftTime = left.createdAt;
          final rightTime = right.createdAt;
          if (leftTime == null && rightTime == null) return 0;
          if (leftTime == null) return 1;
          if (rightTime == null) return -1;
          return rightTime.compareTo(leftTime);
        });
  if (filter == WorkerDashboardRequestFilter.nearby) {
    if (workerCurrentPosition == null ||
        !isValidJobCoordinate(workerCurrentPosition)) {
      return [];
    }
    final nearby = eligible.where((request) {
      final position = request.areaPosition;
      return request.modality.needsLocation &&
          position != null &&
          isValidJobCoordinate(position) &&
          distanceMetersBetween(workerCurrentPosition, position) <=
              workerNearbyRadiusMeters +
                  0.000001; // Floating-point boundary tolerance (1 micrometre).
    }).toList();
    // List.sort is not stable; preserve newest-first order for equal distances.
    final recentOrder = {
      for (var i = 0; i < eligible.length; i++) eligible[i].id: i,
    };
    nearby.sort((left, right) {
      final comparison =
          distanceMetersBetween(
            workerCurrentPosition,
            left.areaPosition!,
          ).compareTo(
            distanceMetersBetween(workerCurrentPosition, right.areaPosition!),
          );
      return comparison == 0
          ? recentOrder[left.id]!.compareTo(recentOrder[right.id]!)
          : comparison;
    });
    return nearby;
  }
  return filter == WorkerDashboardRequestFilter.recent
      ? eligible.take(5).toList(growable: false)
      : eligible;
}

bool matchesWorkerDashboardSearch(ServiceRequest request, String query) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  return [
    request.title,
    request.category,
    request.clientName,
    request.description,
    request.location,
    request.modality.label,
  ].any((value) => value.toLowerCase().contains(normalized));
}

class _WorkerDashboard extends StatefulWidget {
  const _WorkerDashboard({
    required this.worker,
    required this.verificationState,
  });

  final AppUser worker;
  final WorkerVerificationUiState verificationState;

  @override
  State<_WorkerDashboard> createState() => _WorkerDashboardState();
}

class _WorkerDashboardState extends State<_WorkerDashboard>
    with WidgetsBindingObserver {
  final _nearbyLocation = NearbyLocationController();
  var _filter = WorkerDashboardRequestFilter.recent;
  late Stream<List<ServiceRequest>> _requestStream;
  late Stream<List<ServiceApplication>> _applicationStream;

  void _loadJobStreams() {
    final repository = ServiceRequestRepository();
    _requestStream = repository.watchAvailable();
    _applicationStream = repository.watchWorkerApplications(widget.worker.id);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadJobStreams();
    _nearbyLocation.addListener(_locationChanged);
    _nearbyLocation.refresh(); // Inspect existing permission without prompting.
  }

  void _locationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _WorkerDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.worker.id != widget.worker.id) {
      _loadJobStreams();
      _nearbyLocation.invalidate();
      _nearbyLocation.refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nearbyLocation.removeListener(_locationChanged);
    _nearbyLocation.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _nearbyLocation.invalidate();
    } else if (state == AppLifecycleState.resumed &&
        _filter == WorkerDashboardRequestFilter.nearby) {
      _nearbyLocation.refresh();
    }
  }

  void _selectRequestFilter(WorkerDashboardRequestFilter filter) {
    setState(() => _filter = filter);
    _nearbyLocation.invalidate();
    _nearbyLocation.refresh();
  }

  Future<void> _loadLocation() =>
      _nearbyLocation.refresh(requestPermission: true);
  Future<void> _openLocationSettings() => _nearbyLocation.openSettings();

  Widget _jobsError(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton(
            onPressed: () => setState(_loadJobStreams),
            child: const Text('Retry jobs'),
          ),
        ],
      ),
    ),
  );

  Future<void> _openRequest(ServiceRequest request) async {
    await _openJob(context, request, widget.worker);
    if (!mounted || _filter != WorkerDashboardRequestFilter.nearby) return;
    _nearbyLocation.invalidate();
    await _nearbyLocation.refresh();
  }

  String? _distanceLabel(ServiceRequest request) {
    // Online jobs have no place to measure distance to.
    if (!request.modality.needsLocation) return null;
    final jobPosition = request.areaPosition;
    if (jobPosition == null) return 'Distance unavailable';
    if (_nearbyLocation.loading) return 'Finding distance\u2026';
    final workerPosition = _nearbyLocation.position;
    if (workerPosition == null) return 'Distance unavailable';
    final toJob = formatDistance(
      distanceMetersBetween(workerPosition, jobPosition),
      approximate: true,
    );
    // For errands, the job position is the pickup.
    final tripKm = request.distanceKm;
    if (!request.isErrand || tripKm == null) return toJob;
    return '$toJob to pickup · ${tripKm.toStringAsFixed(1)} km trip';
  }

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return StreamBuilder<List<ServiceRequest>>(
      stream: _requestStream,
      builder: (context, requestSnapshot) {
        if (requestSnapshot.hasError) {
          return _jobsError(
            'Could not load jobs. Check your connection and try again.',
          );
        }
        if (!requestSnapshot.hasData) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Loading job requests...'),
              ],
            ),
          );
        }
        return ServiceDeadlineBuilder(
          requests: requestSnapshot.data!,
          builder: (context, now) => StreamBuilder<List<ServiceApplication>>(
            stream: _applicationStream,
            builder: (context, applicationSnapshot) {
              if (applicationSnapshot.hasError) {
                return _jobsError(
                  'Could not load your applications. Check your connection and try again.',
                );
              }
              if (!applicationSnapshot.hasData) {
                return const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Checking your applications...'),
                    ],
                  ),
                );
              }
              final allEligible = filterWorkerDashboardRequests(
                workerId: widget.worker.id,
                requests: requestSnapshot.data!,
                applications: applicationSnapshot.data!,
                filter: WorkerDashboardRequestFilter.available,
                now: now,
              );
              final requests = filterWorkerDashboardRequests(
                workerId: widget.worker.id,
                requests: requestSnapshot.data!,
                applications: applicationSnapshot.data!,
                filter: _filter,
                now: now,
                workerCurrentPosition: _nearbyLocation.position,
              );
              return ColoredBox(
                color: palette.background,
                child: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                        children: [
                          _WorkerDashboardHeader(worker: widget.worker),
                          const SizedBox(height: 14),
                          _WorkerDashboardSearchField(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    WorkerSearchScreen(worker: widget.worker),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const _WorkerHeroBannerCarousel(),
                          if (!widget.verificationState.isVerified) ...[
                            const SizedBox(height: 14),
                            _VerificationBanner(
                              state: widget.verificationState,
                              onTap: () =>
                                  _openVerification(context, widget.worker),
                            ),
                          ],
                          if (_filter != WorkerDashboardRequestFilter.nearby &&
                              _nearbyLocation.error != null &&
                              requests.any(
                                (request) => request.areaPosition != null,
                              )) ...[
                            const SizedBox(height: 14),
                            _LocationStatusBanner(
                              error: _nearbyLocation.error!,
                              onRetry: _loadLocation,
                              onOpenSettings: _openLocationSettings,
                            ),
                          ],
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Job Requests',
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${allEligible.length} open',
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _WorkerRequestFilter(
                            selected: _filter,
                            onChanged: _selectRequestFilter,
                          ),
                          const SizedBox(height: 14),
                          if (_filter ==
                              WorkerDashboardRequestFilter.nearby) ...[
                            WorkerNearbyLocationPanel(
                              controller: _nearbyLocation,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (_filter == WorkerDashboardRequestFilter.nearby &&
                              (_nearbyLocation.loading ||
                                  _nearbyLocation.position == null))
                            const SizedBox.shrink()
                          else if (requests.isEmpty &&
                              _filter == WorkerDashboardRequestFilter.nearby)
                            const Text(
                              'No open jobs within 10 km of your current location. Refresh after moving or check Recent for more jobs.',
                            )
                          else if (requests.isEmpty)
                            const _EmptyWorkerRequests()
                          else
                            for (final request in requests) ...[
                              _WorkerRequestCard(
                                request: request,
                                distanceLabel: _distanceLabel(request),
                                onTap: () => _openRequest(request),
                              ),
                              const SizedBox(height: 14),
                            ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _WorkerDashboardSearchField extends StatelessWidget {
  const _WorkerDashboardSearchField({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return Material(
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: InkWell(
        key: const ValueKey('worker-dashboard-search'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search, color: palette.muted, size: 22),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'Search users or services...',
                  style: TextStyle(color: palette.muted, fontSize: 13),
                ),
              ),
              Icon(Icons.chevron_right, color: palette.muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkerHeroBannerCarousel extends StatefulWidget {
  const _WorkerHeroBannerCarousel();

  @override
  State<_WorkerHeroBannerCarousel> createState() =>
      _WorkerHeroBannerCarouselState();
}

class _WorkerHeroBannerCarouselState extends State<_WorkerHeroBannerCarousel> {
  static const _assets = [
    'assets/dashboard/worker_fees_banner.svg',
    'assets/dashboard/worker_banner_2.svg',
    'assets/dashboard/worker_banner_3.svg',
  ];

  final _controller = PageController();
  var _currentPage = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 2.5,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: _assets.length,
            onPageChanged: (page) => setState(() => _currentPage = page),
            itemBuilder: (context, index) => Semantics(
              image: true,
              label:
                  'Worker dashboard promotion ${index + 1} of ${_assets.length}',
              child: SvgPicture.asset(
                _assets[index],
                key: ValueKey('worker-hero-slide-$index'),
                fit: BoxFit.cover,
              ),
            ),
          ),
          Positioned(
            bottom: 7,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0x66000000),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(
                    _assets.length,
                    (index) => AnimatedContainer(
                      key: ValueKey('worker-hero-indicator-$index'),
                      duration: const Duration(milliseconds: 180),
                      width: index == _currentPage ? 14 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: index == _currentPage
                            ? const Color(0xFFFFC72C)
                            : Colors.white70,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _WorkerDashboardHeader extends StatelessWidget {
  const _WorkerDashboardHeader({required this.worker});

  final AppUser worker;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    final name = worker.fullName.trim().isEmpty ? 'Worker' : worker.fullName;
    return Row(
      children: [
        LiveProfileAvatar(
          userId: worker.id,
          fallbackName: name,
          fallbackPhotoBase64: worker.photoBase64,
          joinedAt: worker.createdAt,
          radius: 24,
          backgroundColor: AppTheme.ink,
          foregroundColor: AppTheme.yellow,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hello 👋',
                style: TextStyle(color: palette.muted, fontSize: 13),
              ),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(15),
          child: IconButton(
            key: const ValueKey('worker-notifications'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => _WorkerNotifications(worker: worker),
              ),
            ),
            icon: NotificationUnreadBadge(
              role: UserRole.worker,
              userId: worker.id,
              child: Icon(
                Icons.notifications_none_rounded,
                color: palette.text,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WorkerRequestFilter extends StatelessWidget {
  const _WorkerRequestFilter({required this.selected, required this.onChanged});

  final WorkerDashboardRequestFilter selected;
  final ValueChanged<WorkerDashboardRequestFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.segment,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children:
            const [
              WorkerDashboardRequestFilter.recent,
              WorkerDashboardRequestFilter.nearby,
            ].map((filter) {
              final active = filter == selected;
              return Expanded(
                child: InkWell(
                  key: ValueKey('worker-filter-${filter.name}'),
                  onTap: () => onChanged(filter),
                  borderRadius: BorderRadius.circular(17),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? context.inkFill : Colors.transparent,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Text(
                      filter == WorkerDashboardRequestFilter.recent
                          ? 'All'
                          : 'Nearby',
                      style: TextStyle(
                        color: active ? Colors.white : palette.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
      ),
    );
  }
}

class _LocationStatusBanner extends StatelessWidget {
  const _LocationStatusBanner({
    required this.error,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final DeviceLocationException error;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    final requiresSettings =
        error.failure == DeviceLocationFailure.serviceDisabled ||
        error.failure == DeviceLocationFailure.permissionPermanentlyDenied;
    return Material(
      color: palette.softSurface,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.location_off_outlined, color: context.themeInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Distance unavailable',
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    error.userMessage,
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                  TextButton(
                    onPressed: requiresSettings ? onOpenSettings : onRetry,
                    child: Text(
                      requiresSettings ? 'Open settings' : 'Try again',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkerRequestCard extends StatelessWidget {
  const _WorkerRequestCard({
    required this.request,
    required this.onTap,
    this.distanceLabel,
  });

  final ServiceRequest request;
  final VoidCallback onTap;
  final String? distanceLabel;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return Material(
      color: palette.softSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 14, 18),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: AppTheme.softYellow,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.work_outline_rounded,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      request.clientName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.muted, fontSize: 13),
                    ),
                    Text(
                      '${request.placeLabel} · ₱${request.budget.toStringAsFixed(0)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.muted, fontSize: 13),
                    ),
                    Text(
                      serviceScheduleLabel(request),
                      style: TextStyle(color: palette.muted, fontSize: 12),
                    ),
                    StaffingSummary(request: request, compact: true),
                    if (distanceLabel != null)
                      Text(
                        distanceLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.yellow,
                  foregroundColor: const Color(0xFF171717),
                  elevation: 0,
                  minimumSize: const Size(70, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: const Text(
                  'View',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyWorkerRequests extends StatelessWidget {
  const _EmptyWorkerRequests();

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: palette.softSurface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Text(
        'No available job requests right now.',
        textAlign: TextAlign.center,
        style: TextStyle(color: palette.muted),
      ),
    );
  }
}

enum _WorkerBookingFilter { recent, completed }

class _WorkerBookingEntry {
  const _WorkerBookingEntry({required this.application, required this.request});

  final ServiceApplication application;
  final ServiceRequest request;
}

class _WorkerJobs extends StatefulWidget {
  const _WorkerJobs({required this.worker});

  final AppUser worker;

  @override
  State<_WorkerJobs> createState() => _WorkerJobsState();
}

class _WorkerJobsState extends State<_WorkerJobs> {
  final _searchController = TextEditingController();
  var _filter = _WorkerBookingFilter.recent;
  String _query = '';
  String? _applicationsKey;
  Future<List<_WorkerBookingEntry>>? _bookingsFuture;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<_WorkerBookingEntry>> _bookingsFor(
    List<ServiceApplication> applications,
    List<ServiceRequest> assignedJobs,
  ) {
    final applicationKey = applications
        .map(
          (application) =>
              '${application.requestId}:${application.status.name}:'
              '${application.appliedAt?.millisecondsSinceEpoch ?? 0}',
        )
        .join('|');
    final jobKey = assignedJobs
        .map((request) => '${request.id}:${request.status.name}')
        .join('|');
    final key = '$applicationKey::$jobKey';
    if (_applicationsKey == key && _bookingsFuture != null) {
      return _bookingsFuture!;
    }
    _applicationsKey = key;
    final assignedById = {
      for (final request in assignedJobs) request.id: request,
    };
    _bookingsFuture =
        Future.wait(
          applications.map((application) async {
            final request =
                assignedById[application.requestId] ??
                await ServiceRequestRepository().getRequest(
                  application.requestId,
                );
            return request == null
                ? null
                : _WorkerBookingEntry(
                    application: application,
                    request: request,
                  );
          }),
        ).then((entries) {
          final resolved = entries.whereType<_WorkerBookingEntry>().toList();
          resolved.sort((left, right) {
            final leftDate =
                left.application.appliedAt ??
                left.request.createdAt ??
                DateTime(0);
            final rightDate =
                right.application.appliedAt ??
                right.request.createdAt ??
                DateTime(0);
            return rightDate.compareTo(leftDate);
          });
          return resolved;
        });
    return _bookingsFuture!;
  }

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return ColoredBox(
      color: palette.background,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: ColoredBox(
              color: palette.background,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                    child: Text(
                      'Bookings',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _WorkerBookingsSearch(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _WorkerBookingsFilter(
                      selected: _filter,
                      onChanged: (filter) => setState(() => _filter = filter),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.zero,
                      ),
                      child: StreamBuilder<List<ServiceApplication>>(
                        stream: ServiceRequestRepository()
                            .watchWorkerApplications(widget.worker.id),
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  'Could not load bookings:\n${snapshot.error}',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            );
                          }
                          if (!snapshot.hasData) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          return StreamBuilder<List<ServiceRequest>>(
                            stream: ServiceRequestRepository().watchWorkerJobs(
                              widget.worker.id,
                            ),
                            builder: (context, jobsSnapshot) {
                              if (jobsSnapshot.hasError) {
                                return Center(
                                  child: Text(
                                    'Could not update bookings:\n'
                                    '${jobsSnapshot.error}',
                                    textAlign: TextAlign.center,
                                  ),
                                );
                              }
                              if (!jobsSnapshot.hasData) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }
                              return FutureBuilder<List<_WorkerBookingEntry>>(
                                future: _bookingsFor(
                                  snapshot.data!,
                                  jobsSnapshot.data!,
                                ),
                                builder: (context, bookingsSnapshot) {
                                  if (bookingsSnapshot.hasError) {
                                    return Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Text(
                                          'Could not load booking details:\n'
                                          '${bookingsSnapshot.error}',
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    );
                                  }
                                  if (!bookingsSnapshot.hasData) {
                                    return const Center(
                                      child: CircularProgressIndicator(),
                                    );
                                  }
                                  final bookings = bookingsSnapshot.data!.where(
                                    (entry) {
                                      final completed =
                                          entry.request.status ==
                                          ServiceRequestStatus.completed;
                                      final matchesFilter =
                                          _filter ==
                                              _WorkerBookingFilter.completed
                                          ? completed
                                          : !completed;
                                      if (!matchesFilter) return false;
                                      if (_query.isEmpty) return true;
                                      return entry.request.title
                                              .toLowerCase()
                                              .contains(_query) ||
                                          entry.request.location
                                              .toLowerCase()
                                              .contains(_query) ||
                                          entry.request.clientName
                                              .toLowerCase()
                                              .contains(_query);
                                    },
                                  ).toList();
                                  if (bookings.isEmpty) {
                                    return _WorkerBookingsEmptyState(
                                      completed:
                                          _filter ==
                                          _WorkerBookingFilter.completed,
                                      searching: _query.isNotEmpty,
                                    );
                                  }
                                  return ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(
                                      30,
                                      28,
                                      30,
                                      24,
                                    ),
                                    itemCount: bookings.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 12),
                                    itemBuilder: (context, index) =>
                                        _WorkerBookingCard(
                                          entry: bookings[index],
                                          onTap: () => _openJob(
                                            context,
                                            bookings[index].request,
                                            widget.worker,
                                          ),
                                        ),
                                  );
                                },
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkerBookingsSearch extends StatelessWidget {
  const _WorkerBookingsSearch({
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return Material(
      color: palette.surface,
      elevation: 0,
      borderRadius: BorderRadius.circular(14),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: TextStyle(color: palette.text, fontSize: 12),
        decoration: InputDecoration(
          hintText: 'Search recent bookings ....',
          hintStyle: const TextStyle(color: Color(0xFF858585), fontSize: 11),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: Color(0xFF727272),
            size: 20,
          ),
          suffixIcon: Container(
            margin: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppTheme.yellow,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: AppTheme.ink,
              size: 20,
            ),
          ),
          filled: true,
          fillColor: palette.surface,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ),
      ),
    );
  }
}

class _WorkerBookingsFilter extends StatelessWidget {
  const _WorkerBookingsFilter({
    required this.selected,
    required this.onChanged,
  });

  final _WorkerBookingFilter selected;
  final ValueChanged<_WorkerBookingFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: _WorkerBookingFilter.values.map((filter) {
          final active = selected == filter;
          return Expanded(
            child: InkWell(
              key: ValueKey('worker-bookings-filter-${filter.name}'),
              onTap: () => onChanged(filter),
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? AppTheme.yellow : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  filter == _WorkerBookingFilter.recent
                      ? 'Recent'
                      : 'Completed',
                  style: TextStyle(
                    color: active ? AppTheme.ink : palette.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _WorkerBookingCard extends StatelessWidget {
  const _WorkerBookingCard({required this.entry, required this.onTap});

  final _WorkerBookingEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    final request = entry.request;
    final (statusLabel, _) = _workerBookingStatus(entry);
    return Material(
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 82),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 13),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        request.location.isEmpty
                            ? 'Location unavailable'
                            : request.placeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 11),
                      ),
                      Text(
                        serviceScheduleLabel(request),
                        style: TextStyle(color: palette.muted, fontSize: 11),
                      ),
                      Text(
                        'Budget: ₱${request.budget.toStringAsFixed(0)}',
                        style: TextStyle(color: palette.muted, fontSize: 11),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: palette.text,
                  size: 32,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkerBookingsEmptyState extends StatelessWidget {
  const _WorkerBookingsEmptyState({
    required this.completed,
    required this.searching,
  });

  final bool completed;
  final bool searching;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Text(
        searching
            ? 'No bookings match your search.'
            : completed
            ? 'No completed bookings yet.'
            : 'No recent bookings yet.',
        textAlign: TextAlign.center,
        style: TextStyle(color: context.themeMuted),
      ),
    ),
  );
}

(String, Color) _workerBookingStatus(_WorkerBookingEntry entry) {
  final requestStatus = entry.request.status;
  if (requestStatus == ServiceRequestStatus.completed) {
    return ('COMPLETED', AppTheme.ink);
  }
  if (requestStatus == ServiceRequestStatus.cancelled) {
    return ('CANCELLED', AppTheme.ink);
  }
  if (requestStatus == ServiceRequestStatus.ongoing) {
    return ('ONGOING', AppTheme.ink);
  }
  return switch (entry.application.status) {
    ServiceApplicationStatus.accepted => ('ACCEPTED', AppTheme.ink),
    ServiceApplicationStatus.rejected => ('REJECTED', AppTheme.ink),
    ServiceApplicationStatus.pending => ('PENDING', AppTheme.ink),
    ServiceApplicationStatus.withdrawn => ('WITHDRAWN', AppTheme.ink),
  };
}

Future<void> _openJob(
  BuildContext context,
  ServiceRequest request,
  AppUser worker,
) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => WorkerJobDetailsScreen(request: request, worker: worker),
    ),
  );
}

void _openVerification(BuildContext context, AppUser worker) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => WorkerVerificationScreen(profile: worker),
    ),
  );
}

class _WorkerMessages extends StatelessWidget {
  const _WorkerMessages({required this.worker, required this.onBack});

  final AppUser worker;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => ConversationInboxScreen(
    userId: worker.id,
    role: UserRole.worker,
    counterpartIdField: 'clientId',
    counterpartNameField: 'clientName',
    onBack: onBack,
    onOpenConversation: (conversationId, name) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ClientChatScreen(
          conversationId: conversationId,
          otherPersonName: name,
        ),
      ),
    ),
  );
}

class _WorkerProfile extends StatelessWidget {
  const _WorkerProfile({required this.worker, required this.verificationState});

  final AppUser worker;
  final WorkerVerificationUiState verificationState;

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(worker.id)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Could not load profile: ${snapshot.error}'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!.data() ?? <String, dynamic>{};
          return _WorkerProfileView(
            worker: AppUser.fromMap(worker.id, {...data, 'role': 'worker'}),
            data: data,
            verificationState: verificationState,
          );
        },
      );
}

class _WorkerProfileView extends StatelessWidget {
  const _WorkerProfileView({
    required this.worker,
    required this.data,
    required this.verificationState,
  });

  final AppUser worker;
  final Map<String, dynamic> data;
  final WorkerVerificationUiState verificationState;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = dark ? const Color(0xFF1B1B1B) : const Color(0xFFFFFFFF);
    final surface = dark ? const Color(0xFF2C2C2C) : Colors.white;
    final text = dark ? const Color(0xFFF2F2F2) : AppTheme.ink;
    final muted = dark ? const Color(0xFFB6B6B6) : AppTheme.muted;
    final name = worker.fullName.trim().isEmpty ? 'Worker' : worker.fullName;
    final createdAt = data['createdAt'];
    final since = createdAt is Timestamp
        ? createdAt.toDate().year.toString()
        : (FirebaseAuth.instance.currentUser?.metadata.creationTime?.year
                  .toString() ??
              '—');

    return DecoratedBox(
      decoration: BoxDecoration(color: background),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
            children: [
              Text(
                'Profile',
                style: TextStyle(
                  color: text,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
                decoration: _workerProfileCardDecoration(surface),
                child: Column(
                  children: [
                    _WorkerProfilePhoto(worker: worker),
                    const SizedBox(height: 12),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: text,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    _WorkerVerificationBadge(state: verificationState),
                    const SizedBox(height: 21),
                    Divider(color: muted.withValues(alpha: 0.18), height: 1),
                    const SizedBox(height: 18),
                    AccountRatingBuilder(
                      userId: worker.id,
                      builder: (context, rating) =>
                          StreamBuilder<List<ServiceApplication>>(
                            stream: ServiceRequestRepository()
                                .watchWorkerApplications(worker.id),
                            builder: (context, applications) => Row(
                              children: [
                                _WorkerProfileStat(
                                  value: applications.hasData
                                      ? '${applications.data!.length}'
                                      : '—',
                                  label: 'Jobs',
                                  text: text,
                                  muted: muted,
                                ),
                                _WorkerProfileStat(
                                  value: rating.displayAverage,
                                  label: rating.label,
                                  text: text,
                                  muted: muted,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ReviewsScreen(
                                        userId: worker.id,
                                        reviewsFor: ReviewsFor.account,
                                      ),
                                    ),
                                  ),
                                ),
                                _WorkerProfileStat(
                                  value: since,
                                  label: 'Since',
                                  text: text,
                                  muted: muted,
                                ),
                              ],
                            ),
                          ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        key: const ValueKey('worker-edit-profile'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ClientEditProfileScreen(
                              initialData: data,
                              photoUrl:
                                  FirebaseAuth.instance.currentUser?.photoURL,
                            ),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: text,
                          side: BorderSide(color: muted.withValues(alpha: 0.3)),
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 2,
                          backgroundColor: surface,
                        ),
                        child: const Text(
                          'Edit Profile',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: _workerProfileCardDecoration(surface),
                child: Column(
                  children: [
                    _WorkerContactRow(
                      icon: Icons.mail_outline,
                      value: worker.email.isEmpty
                          ? 'No email available'
                          : worker.email,
                      text: text,
                      muted: muted,
                    ),
                    _WorkerContactRow(
                      icon: Icons.phone_outlined,
                      value: worker.phoneNumber.isEmpty
                          ? 'No phone number saved'
                          : worker.phoneNumber,
                      text: text,
                      muted: muted,
                    ),
                    _WorkerContactRow(
                      icon: Icons.location_on_outlined,
                      value: worker.address.isEmpty
                          ? 'No address saved'
                          : worker.address,
                      text: text,
                      muted: muted,
                      showDivider: false,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              WorkerPortfolio(workerId: worker.id, editable: true),
              const SizedBox(height: 16),
              Material(
                color: surface,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  key: const ValueKey('worker-profile-reviews'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Icon(Icons.reviews_outlined, color: muted),
                  title: Text('Reviews', style: TextStyle(color: text)),
                  subtitle: Text(
                    'See all reviews you received',
                    style: TextStyle(color: muted),
                  ),
                  trailing: Icon(Icons.chevron_right, color: muted),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReviewsScreen(
                        userId: worker.id,
                        reviewsFor: ReviewsFor.account,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Material(
                color: surface,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  key: const ValueKey('worker-profile-settings'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Icon(Icons.settings_outlined, color: muted),
                  title: Text('Settings', style: TextStyle(color: text)),
                  trailing: Icon(Icons.chevron_right, color: muted),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _WorkerSettingsScreen(profile: worker),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkerProfilePhoto extends StatelessWidget {
  const _WorkerProfilePhoto({required this.worker});

  final AppUser worker;

  @override
  Widget build(BuildContext context) {
    final name = worker.fullName.trim().isEmpty ? 'Worker' : worker.fullName;
    return LiveProfileAvatar(
      userId: worker.id,
      fallbackName: name,
      fallbackPhotoBase64: worker.photoBase64,
      joinedAt: worker.createdAt,
      radius: 42,
      backgroundColor: AppTheme.softYellow,
      foregroundColor: AppTheme.ink,
      textStyle: const TextStyle(
        color: AppTheme.ink,
        fontSize: 26,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _WorkerVerificationBadge extends StatelessWidget {
  const _WorkerVerificationBadge({required this.state});

  final WorkerVerificationUiState state;

  @override
  Widget build(BuildContext context) {
    final color = context.inkFill;
    return InkWell(
      onTap: state.isVerified
          ? null
          : () {
              final home = context
                  .findAncestorWidgetOfExactType<WorkerHomeScreen>();
              if (home != null) _openVerification(context, home.profile);
            },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              state.isVerified ? Icons.verified : Icons.schedule,
              size: 12,
              color: Colors.white,
            ),
            const SizedBox(width: 4),
            Text(
              state.statusLabel,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkerProfileStat extends StatelessWidget {
  const _WorkerProfileStat({
    required this.value,
    required this.label,
    required this.text,
    required this.muted,
    this.onTap,
  });

  final String value;
  final String label;
  final Color text;
  final Color muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: muted, fontSize: 11)),
          ],
        ),
      ),
    ),
  );
}

class _WorkerContactRow extends StatelessWidget {
  const _WorkerContactRow({
    required this.icon,
    required this.value,
    required this.text,
    required this.muted,
    this.showDivider = true,
  });

  final IconData icon;
  final String value;
  final Color text;
  final Color muted;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: [
        SizedBox(
          height: 54,
          child: Row(
            children: [
              Icon(icon, color: muted, size: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: text, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        if (showDivider)
          Divider(height: 1, indent: 32, color: muted.withValues(alpha: 0.16)),
      ],
    ),
  );
}

BoxDecoration _workerProfileCardDecoration(Color surface) => BoxDecoration(
  color: surface,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(
    color: surface.computeLuminance() < 0.5
        ? const Color(0xFF494949)
        : AppTheme.line,
  ),
);

class _WorkerSettingsScreen extends StatelessWidget {
  const _WorkerSettingsScreen({required this.profile});

  final AppUser profile;

  @override
  Widget build(BuildContext context) => SwiftServeSettingsScreen(
    darkModeTitle: 'Dark mode',
    darkModeSubtitle: 'Use the dark theme across worker screens',
    darkModeToggleKey: const ValueKey('worker-dark-mode-toggle'),
    profile: profile,
  );
}

class _WorkerBottomNavigation extends StatelessWidget {
  const _WorkerBottomNavigation({
    required this.selectedIndex,
    required this.workerId,
    required this.onSelected,
  });

  final int selectedIndex;
  final String workerId;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = _WorkerPalette.of(context);
    return ColoredBox(
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Container(
              margin: const EdgeInsets.fromLTRB(20, 7, 20, 12),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Row(
                children: [
                  _WorkerNavItem(
                    icon: Icons.home_outlined,
                    label: 'Home',
                    selected: selectedIndex == 0,
                    palette: palette,
                    onTap: () => onSelected(0),
                  ),
                  _WorkerNavItem(
                    icon: Icons.calendar_month_outlined,
                    label: 'Bookings',
                    selected: selectedIndex == 1,
                    palette: palette,
                    onTap: () => onSelected(1),
                  ),
                  _WorkerNavItem(
                    icon: Icons.chat_bubble_outline,
                    label: 'Chat',
                    selected: selectedIndex == 2,
                    palette: palette,
                    badgeUserId: workerId,
                    onTap: () => onSelected(2),
                  ),
                  _WorkerNavItem(
                    icon: Icons.person_outline,
                    label: 'Profile',
                    selected: selectedIndex == 3,
                    palette: palette,
                    onTap: () => onSelected(3),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkerNavItem extends StatelessWidget {
  const _WorkerNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.palette,
    this.badgeUserId,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final _WorkerPalette palette;
  final String? badgeUserId;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 28,
              decoration: BoxDecoration(
                color: selected ? AppTheme.yellow : null,
                borderRadius: BorderRadius.circular(15),
              ),
              alignment: Alignment.center,
              child: badgeUserId == null
                  ? Icon(icon, color: palette.text, size: 20)
                  : ConversationUnreadBadge(
                      role: UserRole.worker,
                      userId: badgeUserId,
                      child: Icon(icon, color: palette.text, size: 20),
                    ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: palette.text,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _VerificationBanner extends StatelessWidget {
  const _VerificationBanner({required this.state, required this.onTap});

  final WorkerVerificationUiState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: ListTile(
      leading: const Icon(Icons.verified_user_outlined),
      title: Text(state.bannerTitle),
      subtitle: Text(state.description),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

/// Handles verification updates, which are not associated with a job request.
Future<bool> openWorkerVerificationNotification({
  required BuildContext context,
  required Map<String, dynamic> notification,
  required AppUser worker,
  required Future<void> Function() markAsRead,
}) async {
  if (!isVerificationNotification(notification)) {
    return false;
  }
  await markAsRead();
  if (context.mounted) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => WorkerVerificationScreen(profile: worker),
      ),
    );
  }
  return true;
}

class _WorkerNotifications extends StatelessWidget {
  const _WorkerNotifications({required this.worker});

  final AppUser worker;

  Future<void> _deleteNotification(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> notification,
  ) async {
    final confirmed = await showActionConfirmation(
      context,
      title: 'Delete notification?',
      message:
          'Are you sure you want to delete this notification? This action cannot be undone.',
      confirmLabel: 'Delete',
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed) return;
    try {
      await notification.reference.delete();
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Notification deleted.')));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete notification: $error')),
      );
    }
  }

  Future<void> _openNotification(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> notification,
  ) async {
    final data = notification.data();
    final requestId = data['requestId']?.toString();
    final type = data['type']?.toString();
    try {
      if (await openWorkerVerificationNotification(
        context: context,
        notification: data,
        worker: worker,
        markAsRead: () => notification.reference.update({'read': true}),
      )) {
        return;
      }
      if (type == 'reviewReceived' ||
          (type == null && data['title'] == 'New review received')) {
        await notification.reference.update({'read': true});
        if (!context.mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ReviewsScreen(userId: worker.id, reviewsFor: ReviewsFor.worker),
          ),
        );
        return;
      }
      if (requestId == null || requestId.isEmpty) {
        throw StateError('This notification has no linked request.');
      }
      final requestDocument = await FirebaseFirestore.instance
          .collection('service_requests')
          .doc(requestId)
          .get();
      if (!requestDocument.exists) {
        throw StateError('This service request is no longer available.');
      }
      await notification.reference.update({'read': true});
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WorkerJobDetailsScreen(
            request: ServiceRequest.fromDocument(requestDocument),
            worker: worker,
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open notification: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = dark ? const Color(0xFF171717) : const Color(0xFFFFFFFF);
    final surface = dark ? const Color(0xFF2C2C2C) : Colors.white;
    final text = dark ? const Color(0xFFF3F3F3) : AppTheme.ink;
    final muted = dark ? const Color(0xFFB8B8B8) : AppTheme.muted;

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        foregroundColor: text,
        leading: IconButton(
          key: const ValueKey('worker-notifications-back'),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Notifications'),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: RoleNotificationFeed(
              uid: FirebaseAuth.instance.currentUser?.uid ?? '',
              role: UserRole.worker,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Could not load notifications:\n'
                        '${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: text),
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final notifications = snapshot.data!;
                if (notifications.isEmpty) {
                  return Center(
                    child: Text(
                      'No notifications yet.',
                      style: TextStyle(color: muted),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                  itemCount: notifications.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final notification = notifications[index];
                    final data = notification.data();
                    return NotificationSwipeActions(
                      key: ValueKey('worker-notification-${notification.id}'),
                      actionKeyPrefix: 'worker-notification-${notification.id}',
                      onViewDetails: () =>
                          _openNotification(context, notification),
                      onDelete: () =>
                          _deleteNotification(context, notification),
                      child: _WorkerNotificationCard(
                        title: (data['title'] ?? 'Update').toString(),
                        body: (data['body'] ?? '').toString(),
                        opened: data['read'] == true,
                        surface: surface,
                        text: text,
                        muted: muted,
                        onTap: () => _openNotification(context, notification),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkerNotificationCard extends StatelessWidget {
  const _WorkerNotificationCard({
    required this.title,
    required this.body,
    required this.opened,
    required this.surface,
    required this.text,
    required this.muted,
    required this.onTap,
  });

  final String title;
  final String body;
  final bool opened;
  final Color surface;
  final Color text;
  final Color muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: surface,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: Theme.of(context).dividerColor),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 94),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 38,
                child: Icon(
                  opened
                      ? Icons.notifications_none_rounded
                      : Icons.notifications_rounded,
                  color: opened ? muted : AppTheme.yellow,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: text,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 11, height: 1.2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: text, size: 30),
            ],
          ),
        ),
      ),
    ),
  );
}
