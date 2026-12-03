// =============================================================================
// PARENT / GUARDIAN  -  Parent Portal
// Everything for this role is in this file:
//   1. MENU       the sidebar items
//   2. DASHBOARD  the cards and activity list
//   3. PAGES      which page each menu item opens
// A parent's children are listed in user.childIds.
// =============================================================================

import 'package:flutter/material.dart';

import '../auth/app_user.dart';
import '../auth/user_role.dart';
import '../shared/widgets.dart';
import 'workspace_config.dart';

const _title = 'Parent Portal';

final parentWorkspace = WorkspaceConfig(
  role: UserRole.parent,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined,
      'Your children at a glance'),
  NavItem('My Children', Icons.family_restroom_outlined,
      'Profiles of your children'),
  NavItem('Results & Report Cards', Icons.grading_outlined,
      'Marks and term reports'),
  NavItem('Attendance', Icons.fact_check_outlined,
      'Attendance for each child'),
  NavItem('Fees & Payments', Icons.payments_outlined,
      'Balances, invoices and receipts'),
  NavItem('Messages', Icons.forum_outlined,
      'Talk to teachers and the school'),
  NavItem('Announcements', Icons.campaign_outlined, 'News and events'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
  // case 'Fees & Payments':
  //   return FeesPage(childIds: user.childIds);
    default:
      return ModulePlaceholderPage(item: item, workspaceTitle: _title);
  }
}

// ----------------------------------------------------------------------------
// 2. DASHBOARD
// ----------------------------------------------------------------------------
Widget _dashboard(AppUser user) {
  return DashboardScaffold(
    stats: [
      StatCard(
          label: 'Children',
          value: '${user.childIds.length}',
          icon: Icons.family_restroom_outlined,
          note: 'Linked to you'),
      const StatCard(
          label: 'Latest Results',
          value: '0',
          icon: Icons.grading_outlined,
          note: 'New this term'),
      const StatCard(
          label: 'Attendance',
          value: '0%',
          icon: Icons.fact_check_outlined,
          note: 'This term'),
      const StatCard(
          label: 'Fee Balance',
          value: '0',
          icon: Icons.payments_outlined,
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