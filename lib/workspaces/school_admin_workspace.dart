import 'dart:async';

import 'package:flutter/material.dart';

import '../admissions/admissions_page.dart';
import '../allocation/teaching_allocation_page.dart';
import '../auth/app_user.dart';
import '../auth/user_role.dart';
import '../calendar/academic_calendar_page.dart';
import '../classes/classes_page.dart';
import '../curriculum/curriculum_page.dart';
import '../marks/mark_sheet_page.dart';
import '../shared/widgets.dart';
import '../staff/staff_page.dart';
import '../students/students_page.dart'; // <-- adjust path if your file lives elsewhere
import 'workspace_config.dart';

const _title = 'School Administration';

final schoolAdminWorkspace = WorkspaceConfig(
  role: UserRole.schoolAdmin,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined, 'Overview of your school'),
  NavItem('Students', Icons.school_outlined,
      'Enrolment, profiles and guardians'),
  NavItem('Admissions', Icons.how_to_reg_outlined,
      'Applications and new intakes'),
  NavItem('Staff', Icons.badge_outlined,
      'Teachers, coordinators, bursar and their accounts'),
  NavItem('Curriculum', Icons.menu_book_outlined,
      'Your school\'s curriculum, stages and programmes'),
  NavItem('Classes & Homerooms', Icons.class_outlined,
      'Classes per year group, capacity and homeroom / form tutors'),
  NavItem('Departments', Icons.apartment_outlined,
      'Academic departments, heads of department and their subjects'),
  NavItem('Teaching Allocation', Icons.assignment_ind_outlined,
      'Assign homeroom tutors and subject teachers to classes'),
  NavItem('Academic Calendar', Icons.event_note_outlined,
      'Academic years, terms, semesters and teaching periods'),
  NavItem('Timetable', Icons.calendar_month_outlined, 'School-wide timetable'),
  NavItem('E-Learning', Icons.cast_for_education_outlined,
      'Online courses, lessons, live classes and assignments'),
  NavItem('Progression & Graduation', Icons.trending_up_outlined,
      'Progression rules, credits and graduation requirements'),
  NavItem('Transcripts & Reports', Icons.description_outlined,
      'Report cards and transcripts per curriculum'),
  NavItem('Fees & Finance', Icons.payments_outlined,
      'Fee structures, invoices and payments'),
  NavItem('Procurement', Icons.shopping_cart_outlined,
      'Purchase requests, orders, suppliers and approvals'),
  NavItem('Payroll', Icons.request_quote_outlined,
      'Salaries, allowances, deductions, payslips and tax'),
  NavItem('Assets & Inventory', Icons.inventory_2_outlined,
      'School property, equipment, stock, maintenance and allocation'),
  NavItem('Communication', Icons.campaign_outlined,
      'Announcements to staff, students and parents'),
  NavItem('Reports', Icons.assessment_outlined,
      'School performance and attendance reports'),
  NavItem('Settings', Icons.settings_outlined,
      'School profile, preferences and permissions'),
];

// ----------------------------------------------------------------------------
// 2. PAGES  (menu item label -> page). Add one case per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return LiveSchoolDashboard(
        user: user,
        repository: schoolDashboardRepository,
        // Hook this to your shell's navigation to jump to a menu page by label.
        onNavigate: null,
      );

    case 'Students':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        // key makes Flutter rebuild the page if the school ever changes
        return StudentsPage(
            key: ValueKey('students-$orgId'), organizationId: orgId);
      }

    case 'Admissions':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return AdmissionsPage(
            key: ValueKey('admissions-$orgId'), organizationId: orgId);
      }

    case 'Staff':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return StaffPage(key: ValueKey('staff-$orgId'), organizationId: orgId);
      }

    case 'Classes & Homerooms':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return ClassesPage(
            key: ValueKey('classes-$orgId'), organizationId: orgId);
      }

    case 'Teaching Allocation':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return TeachingAllocationPage(
            key: ValueKey('allocation-$orgId'), organizationId: orgId);
      }

    case 'Academic Calendar':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return AcademicCalendarPage(
            key: ValueKey('calendar-$orgId'), organizationId: orgId);
      }

    case 'Transcripts & Reports':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return MarkSheetPage(
            key: ValueKey('marksheet-$orgId'), organizationId: orgId);
      }

    case 'Curriculum':
      {
        final orgId = user.organizationId;
        if (orgId == null) {
          return const Center(
            child: Text('Your account is not linked to a school yet.'),
          );
        }
        return CurriculumPage(
            key: ValueKey('curriculum-$orgId'), organizationId: orgId);
      }

    default:
      return ModulePlaceholderPage(item: item, workspaceTitle: _title);
  }
}

// ----------------------------------------------------------------------------
// 3. DASHBOARD DATA
// ----------------------------------------------------------------------------
/// The single place that feeds the dashboard. It must return data for the
/// signed-in user's school only.
final DashboardRepository schoolDashboardRepository =
PollingDashboardRepository(_fetchDashboard);

Future<SchoolDashboardData> _fetchDashboard() async {
  return const SchoolDashboardData();
}

class EventItem {
  final String title;
  final String date;
  final String type;
  const EventItem(this.title, this.date, this.type);
}

class SchoolDashboardData {
  const SchoolDashboardData({
    this.currentPeriod = 'No active term',
    this.students = 0,
    this.staff = 0,
    this.attendanceToday = 0,
    this.feesCollectedPct = 0,
    this.attendanceWeek = const [],
    this.events = const [],
  });

  final String currentPeriod; // Term 1 / Semester 2 ...
  final int students, staff;
  final double attendanceToday; // 0..1
  final double feesCollectedPct; // 0..1
  final List<double> attendanceWeek; // Mon..Fri, 0..1
  final List<EventItem> events;
}

// ----------------------------------------------------------------------------
// 4. LIVE DATA SOURCE
// ----------------------------------------------------------------------------
abstract class DashboardRepository {
  /// Emits a fresh snapshot whenever school data changes.
  Stream<SchoolDashboardData> watch();
}

/// Works with any backend: re-runs [fetch] on an interval.
class PollingDashboardRepository implements DashboardRepository {
  PollingDashboardRepository(this.fetch,
      {this.interval = const Duration(seconds: 30)});

  final Future<SchoolDashboardData> Function() fetch;
  final Duration interval;

  @override
  Stream<SchoolDashboardData> watch() {
    late StreamController<SchoolDashboardData> ctrl;
    Timer? timer;

    Future<void> load() async {
      try {
        final d = await fetch();
        if (!ctrl.isClosed) ctrl.add(d);
      } catch (e, st) {
        if (!ctrl.isClosed) ctrl.addError(e, st);
      }
    }

    ctrl = StreamController<SchoolDashboardData>(
      onListen: () {
        load();
        timer = Timer.periodic(interval, (_) => load());
      },
      onCancel: () {
        timer?.cancel();
        ctrl.close();
      },
    );
    return ctrl.stream;
  }
}

// ----------------------------------------------------------------------------
// 5. LIVE DASHBOARD WRAPPER
// ----------------------------------------------------------------------------
class LiveSchoolDashboard extends StatefulWidget {
  const LiveSchoolDashboard({
    super.key,
    required this.user,
    required this.repository,
    this.onNavigate,
  });

  final AppUser user;
  final DashboardRepository repository;
  final void Function(String destination)? onNavigate;

  @override
  State<LiveSchoolDashboard> createState() => _LiveSchoolDashboardState();
}

class _LiveSchoolDashboardState extends State<LiveSchoolDashboard> {
  StreamSubscription<SchoolDashboardData>? _sub;
  SchoolDashboardData? _data;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void didUpdateWidget(covariant LiveSchoolDashboard old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository) _connect();
  }

  void _connect() {
    _sub?.cancel();
    _sub = widget.repository.watch().listen(
          (d) {
        if (!mounted) return;
        setState(() {
          _data = d;
          _error = null;
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() => _error = e);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      if (_error != null) {
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_outlined, size: 40),
            const SizedBox(height: 8),
            const Text('Could not load the dashboard'),
            const SizedBox(height: 8),
            FilledButton(onPressed: _connect, child: const Text('Retry')),
          ]),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return Column(children: [
      // Only shown when something is wrong.
      if (_error != null)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
          color: Colors.orange.withValues(alpha: 0.12),
          child: Row(children: [
            const Expanded(
              child: Text('Connection lost. Showing the last saved data.'),
            ),
            TextButton(onPressed: _connect, child: const Text('Retry')),
          ]),
        ),
      Expanded(
        child: SchoolAdminDashboard(
          user: widget.user,
          data: data,
          onNavigate: widget.onNavigate,
        ),
      ),
    ]);
  }
}

// ----------------------------------------------------------------------------
// 6. DASHBOARD UI
// ----------------------------------------------------------------------------
class SchoolAdminDashboard extends StatelessWidget {
  const SchoolAdminDashboard({
    super.key,
    required this.user,
    required this.data,
    this.onNavigate,
  });

  final AppUser user;
  final SchoolDashboardData data;
  final void Function(String destination)? onNavigate;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(context),
            const SizedBox(height: 24),
            _kpis(c.maxWidth),
            const SizedBox(height: 24),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: _attendanceCard(context)),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: _eventsCard(context)),
              ])
            else ...[
              _attendanceCard(context),
              const SizedBox(height: 16),
              _eventsCard(context),
            ],
          ],
        );
      }),
    );
  }

  Widget _header(BuildContext context) {
    final t = Theme.of(context);
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : (hour < 17 ? 'Good afternoon' : 'Good evening');

    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$greeting, ${user.displayName}',
                style: t.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(data.currentPeriod,
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        ),
        // Appears once navigation is connected, so it is never a dead button.
        if (onNavigate != null)
          FilledButton.icon(
            onPressed: () => onNavigate!('Students'),
            icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
            label: const Text('Add student'),
          ),
      ],
    );
  }

  Widget _kpis(double width) {
    final cards = <Widget>[
      StatCard(
          label: 'Students',
          value: '${data.students}',
          icon: Icons.school_outlined,
          note: 'Enrolled'),
      StatCard(
          label: 'Staff',
          value: '${data.staff}',
          icon: Icons.badge_outlined,
          note: 'Active'),
      StatCard(
          label: 'Attendance',
          value: '${(data.attendanceToday * 100).round()}%',
          icon: Icons.fact_check_outlined,
          note: 'Today'),
      StatCard(
          label: 'Fees collected',
          value: '${(data.feesCollectedPct * 100).round()}%',
          icon: Icons.payments_outlined,
          note: 'This term'),
    ];
    final cols = width >= 900 ? 4 : (width >= 480 ? 2 : 1);
    const gap = 16.0;
    final w = (width - gap * (cols - 1)) / cols;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [for (final c in cards) SizedBox(width: w, child: c)],
    );
  }

  Widget _card(BuildContext context,
      {required String title, required Widget child}) {
    final t = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: t.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: t.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 16),
        child,
      ]),
    );
  }

  Widget _empty(BuildContext context, String message) {
    final t = Theme.of(context);
    return SizedBox(
      height: 160,
      child: Center(
        child: Text(message,
            textAlign: TextAlign.center,
            style: t.textTheme.bodyMedium
                ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      ),
    );
  }

  Widget _attendanceCard(BuildContext context) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'];
    final cs = Theme.of(context).colorScheme;
    final values = data.attendanceWeek.take(days.length).toList();

    return _card(
      context,
      title: 'Attendance this week',
      child: values.isEmpty
          ? _empty(context, 'No attendance recorded yet.')
          : SizedBox(
        height: 160,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('${(values[i] * 100).round()}%',
                        style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 4),
                    Container(
                      height: (110 * values[i]).clamp(4.0, 110.0),
                      margin:
                      const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(days[i], style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _eventsCard(BuildContext context) => _card(
    context,
    title: 'Upcoming events',
    child: data.events.isEmpty
        ? _empty(context, 'No upcoming events.')
        : Column(children: [
      // Show only the next few to keep the page tidy.
      for (final e in data.events.take(4))
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(e.title),
          subtitle: Text(e.type),
          trailing: Text(e.date),
        ),
    ]),
  );
}