// =============================================================================
// CLASS TEACHER
// Everything for this role is in this file:
//   1. MENU       the sidebar items
//   2. DASHBOARD  the cards and activity list
//   3. PAGES      which page each menu item opens
// =============================================================================

import 'package:flutter/material.dart';

import '../auth/app_user.dart';
import '../auth/user_role.dart';
import '../shared/widgets.dart';
import 'workspace_config.dart';

const _title = 'Class Teacher';

final classTeacherWorkspace = WorkspaceConfig(
  role: UserRole.classTeacher,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined, 'Your class at a glance'),
  NavItem('My Class', Icons.groups_outlined,
      'Class list and student profiles'),
  NavItem('Attendance', Icons.fact_check_outlined, 'Daily class attendance'),
  NavItem('Marks Overview', Icons.bar_chart_outlined,
      'Your class\'s results across subjects'),
  NavItem('Report Comments', Icons.rate_review_outlined,
      'Write report card comments'),
  NavItem('Discipline & Welfare', Icons.favorite_border,
      'Behaviour notes and welfare follow-up'),
  NavItem('Parent Communication', Icons.forum_outlined,
      'Messages to parents and guardians'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
  // case 'Attendance':
  //   return const ClassAttendancePage();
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
          label: 'Class Size',
          value: '0',
          icon: Icons.groups_outlined,
          note: 'Students'),
      StatCard(
          label: 'Present Today',
          value: '0',
          icon: Icons.fact_check_outlined,
          note: 'Attendance'),
      StatCard(
          label: 'Comments Pending',
          value: '0',
          icon: Icons.rate_review_outlined,
          note: 'Report cards'),
      StatCard(
          label: 'Parent Messages',
          value: '0',
          icon: Icons.forum_outlined,
          note: 'Unread'),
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