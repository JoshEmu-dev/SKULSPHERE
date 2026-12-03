import 'package:flutter/material.dart';

import '../auth/app_user.dart';
import '../auth/user_role.dart';
import '../shared/widgets.dart';
import 'workspace_config.dart';

const _title = 'Student Portal';

final studentWorkspace = WorkspaceConfig(
  role: UserRole.student,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined,
      'Your school life at a glance'),
  NavItem('My Timetable', Icons.calendar_month_outlined,
      'Your lessons and exam dates'),
  NavItem('Assignments', Icons.assignment_outlined,
      'Homework and submissions'),
  NavItem('My Results', Icons.grading_outlined,
      'Marks, grades and report cards'),
  NavItem('My Attendance', Icons.fact_check_outlined,
      'Your attendance record'),
  NavItem('Fees', Icons.receipt_long_outlined,
      'Your fee balance and payment history'),
  NavItem('Announcements', Icons.campaign_outlined, 'News from the school'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
  // case 'My Results':
  //   return MyResultsPage(studentId: user.studentId!);
    default:
      return ModulePlaceholderPage(item: item, workspaceTitle: _title);
  }
}

// ----------------------------------------------------------------------------
// 2. DASHBOARD
// ----------------------------------------------------------------------------
Widget _dashboard(AppUser user) {
  return DashboardScaffold(
    stats: const [
      StatCard(
          label: 'Lessons Today',
          value: '0',
          icon: Icons.schedule_outlined,
          note: 'On your timetable'),
      StatCard(
          label: 'Assignments Due',
          value: '0',
          icon: Icons.assignment_outlined,
          note: 'This week'),
      StatCard(
          label: 'Latest Average',
          value: '0%',
          icon: Icons.grading_outlined,
          note: 'Most recent exams'),
      StatCard(
          label: 'Fee Balance',
          value: '0',
          icon: Icons.receipt_long_outlined,
          note: 'Outstanding'),
    ],
    activityTitle: 'Recent activity',
    activities: [
      ActivityTile(
          icon: Icons.login,
          title: '${user.displayName} signed in',
          time: 'Just now'),
    ],
  );
}