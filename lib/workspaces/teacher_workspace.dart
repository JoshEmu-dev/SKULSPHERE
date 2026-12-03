// =============================================================================
// TEACHER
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

const _title = 'Teacher';

final teacherWorkspace = WorkspaceConfig(
  role: UserRole.teacher,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined, 'Your day at a glance'),
  NavItem('My Classes', Icons.class_outlined,
      'Classes and subjects you teach'),
  NavItem('Attendance', Icons.fact_check_outlined, 'Lesson attendance'),
  NavItem('Lesson Plans', Icons.edit_note_outlined, 'Plan and submit lessons'),
  NavItem('Assessments', Icons.quiz_outlined,
      'Tests, assignments and homework'),
  NavItem('Marks Entry', Icons.grading_outlined,
      'Enter and edit student marks'),
  NavItem('Messages', Icons.chat_bubble_outline,
      'Messages from staff and parents'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
  // case 'Marks Entry':
  //   return const MarksEntryPage();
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
          label: 'My Classes',
          value: '0',
          icon: Icons.class_outlined,
          note: 'This term'),
      StatCard(
          label: 'Lessons Today',
          value: '0',
          icon: Icons.schedule_outlined,
          note: 'On your timetable'),
      StatCard(
          label: 'Marks Pending',
          value: '0',
          icon: Icons.grading_outlined,
          note: 'To enter'),
      StatCard(
          label: 'Messages',
          value: '0',
          icon: Icons.chat_bubble_outline,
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