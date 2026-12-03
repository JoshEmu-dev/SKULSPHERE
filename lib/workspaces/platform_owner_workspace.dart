// =============================================================================
// PLATFORM OWNER  -  Platform Control Centre
// Everything for this role is in this file:
//   1. MENU       the sidebar items
//   2. DASHBOARD  the cards and activity list
//   3. PAGES      which page each menu item opens
// =============================================================================

import 'package:flutter/material.dart';

import '../auth/app_user.dart';
import '../auth/user_role.dart';
import '../organizations/organizations_page.dart';
import '../shared/widgets.dart';
import 'workspace_config.dart';

const _title = 'Platform Control Centre';

final platformOwnerWorkspace = WorkspaceConfig(
  role: UserRole.platformOwner,
  title: _title,
  nav: _menu,
  pageBuilder: _page,
);

// ----------------------------------------------------------------------------
// 1. MENU
// ----------------------------------------------------------------------------
const _menu = [
  NavItem('Dashboard', Icons.dashboard_outlined,
      'Overview of the whole SchoolSphere platform'),
  NavItem('Organizations', Icons.apartment_outlined,
      'Manage schools, campuses and their status'),
  NavItem('Curricula', Icons.menu_book_outlined,
      'IB, Cambridge, American and other curriculum catalogues'),
  NavItem('Subscriptions', Icons.workspace_premium_outlined,
      'Plans, renewals and feature access'),
  NavItem('Users & Roles', Icons.admin_panel_settings_outlined,
      'Platform staff, permissions and roles'),
  NavItem('Billing', Icons.receipt_long_outlined,
      'Invoices, payments and revenue'),
  NavItem('Analytics', Icons.insights_outlined,
      'Usage and growth across all schools'),
  NavItem('Support', Icons.support_agent_outlined,
      'Tickets and help requests from schools'),
  NavItem('Audit Logs', Icons.history_outlined,
      'Security and activity history'),
  NavItem('Settings', Icons.settings_outlined,
      'Platform-wide configuration'),
];

// ----------------------------------------------------------------------------
// 3. PAGES  (menu item name -> page). Add a line per finished page.
// ----------------------------------------------------------------------------
Widget _page(NavItem item, AppUser user) {
  switch (item.label) {
    case 'Dashboard':
      return _dashboard(user);
    case 'Organizations':
      return const OrganizationsPage();
  // case 'Billing':
  //   return const BillingPage();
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
          label: 'Organizations',
          value: '0',
          icon: Icons.apartment_outlined,
          note: 'Registered schools'),
      StatCard(
          label: 'Active Schools',
          value: '0',
          icon: Icons.verified_outlined,
          note: 'Currently subscribed'),
      StatCard(
          label: 'Total Campuses',
          value: '0',
          icon: Icons.location_city_outlined,
          note: 'Across all schools'),
      StatCard(
          label: 'Monthly Revenue',
          value: '0',
          icon: Icons.account_balance_wallet_outlined,
          note: 'Subscriptions collected'),
    ],
    activityTitle: 'Recent platform activity',
    activities: [
      ActivityTile(
          icon: Icons.login,
          title: '${user.displayName} signed in',
          time: 'Just now'),
      const ActivityTile(
          icon: Icons.apartment_outlined,
          title: 'Organizations module ready',
          time: 'Today'),
    ],
  );
}