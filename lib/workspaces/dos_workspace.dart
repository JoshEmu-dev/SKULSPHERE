// =============================================================================
// DIRECTOR OF STUDIES (DOS)  -  Academics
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

const _title = 'Academics (DOS)';

final dosWorkspace = WorkspaceConfig(
  role: UserRole.dos,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined,
      'Academic overview for the term'),
  NavItem('Academic Calendar', Icons.event_outlined,
      'Terms, holidays and key academic dates'),
  NavItem('Subjects & Curriculum', Icons.menu_book_outlined,
      'Subjects, syllabi and schemes of work'),
  NavItem('Teacher Allocation', Icons.assignment_ind_outlined,
      'Assign teachers to subjects and classes'),
  NavItem('Timetable', Icons.calendar_month_outlined,
      'Build and publish timetables'),
  NavItem('Exams & Assessments', Icons.quiz_outlined,
      'Schedule exams and set grading rules'),
  NavItem('Results & Report Cards', Icons.grading_outlined,
      'Review marks and publish report cards'),
  NavItem('Lesson Plans', Icons.edit_note_outlined,
      'Review teachers\' lesson plans'),
  NavItem('Reports', Icons.assessment_outlined,
      'Academic performance analysis'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
  // case 'Exams & Assessments':
  //   return const ExamsPage();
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
          label: 'Subjects',
          value: '0',
          icon: Icons.menu_book_outlined,
          note: 'Offered this term'),
      StatCard(
          label: 'Exams',
          value: '0',
          icon: Icons.quiz_outlined,
          note: 'Scheduled this term'),
      StatCard(
          label: 'Marks Pending',
          value: '0',
          icon: Icons.pending_actions_outlined,
          note: 'Awaiting teachers'),
      StatCard(
          label: 'Report Cards',
          value: '0',
          icon: Icons.grading_outlined,
          note: 'Ready to publish'),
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