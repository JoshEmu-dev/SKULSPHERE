// =============================================================================
// BURSAR / ACCOUNTANT  -  Finance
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

const _title = 'Finance (Bursar)';

final bursarWorkspace = WorkspaceConfig(
  role: UserRole.bursar,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined,
      'Financial overview for the term'),
  NavItem('Fee Structures', Icons.price_change_outlined,
      'Fees per class, term and programme'),
  NavItem('Invoices', Icons.receipt_long_outlined,
      'Generate and track student invoices'),
  NavItem('Payments', Icons.payments_outlined, 'Record and reconcile payments'),
  NavItem('Arrears', Icons.warning_amber_outlined,
      'Outstanding balances and reminders'),
  NavItem('Expenses', Icons.shopping_cart_outlined,
      'School expenditure and budgets'),
  NavItem('Financial Reports', Icons.assessment_outlined,
      'Income, expenses and statements'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
  // case 'Payments':
  //   return const PaymentsPage();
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
          label: 'Expected Fees',
          value: '0',
          icon: Icons.request_quote_outlined,
          note: 'This term'),
      StatCard(
          label: 'Collected',
          value: '0',
          icon: Icons.payments_outlined,
          note: 'This term'),
      StatCard(
          label: 'Outstanding',
          value: '0',
          icon: Icons.warning_amber_outlined,
          note: 'Arrears'),
      StatCard(
          label: 'Payments Today',
          value: '0',
          icon: Icons.today_outlined,
          note: 'Recorded'),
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