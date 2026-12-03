import 'package:flutter/material.dart';

import '../auth/app_user.dart';
import '../auth/user_role.dart';
import '../shared/widgets.dart';

typedef WorkspacePageBuilder = Widget Function(NavItem item, AppUser user);

/// One workspace = one role's menu + the pages that menu opens.
class WorkspaceConfig {
  const WorkspaceConfig({
    required this.role,
    required this.title,
    required this.nav,
    required this.pageBuilder,
  });

  final UserRole role;
  final String title;
  final List<NavItem> nav;
  final WorkspacePageBuilder pageBuilder;

  Widget buildPage(NavItem item, AppUser user) => pageBuilder(item, user);
}