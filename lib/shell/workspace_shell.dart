import 'package:flutter/material.dart';

import '../auth/app_user.dart';
import '../auth/auth_service.dart';
import '../workspaces/workspaces.dart';

/// Shared layout (sidebar + top bar + content) used by every role.
class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({
    super.key,
    required this.config,
    required this.user,
    required this.isDark,
    required this.onThemeToggle,
    this.onSwitchRole,
  });

  final WorkspaceConfig config;
  final AppUser user;
  final bool isDark;
  final VoidCallback onThemeToggle;
  final VoidCallback? onSwitchRole; // null when the user has a single role

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  static const double _desktopBreakpoint = 960;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int selectedIndex = 0;

  WorkspaceConfig get config => widget.config;

  void _selectItem(int index, {bool closeDrawer = false}) {
    setState(() => selectedIndex = index);
    if (closeDrawer) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= _desktopBreakpoint;
    final item = config.nav[selectedIndex];

    return Scaffold(
      key: _scaffoldKey,
      drawer: isDesktop
          ? null
          : Drawer(child: SafeArea(child: _buildSidebar(isDrawer: true))),
      body: SafeArea(
        child: Row(
          children: [
            if (isDesktop) _buildSidebar(isDrawer: false),
            Expanded(
              child: Column(
                children: [
                  _buildTopBar(isDesktop),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(isDesktop ? 24 : 14),
                      child: config.buildPage(item, widget.user),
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

  Widget _buildSidebar({required bool isDrawer}) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: 270,
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        border: isDrawer
            ? null
            : Border(
            right: BorderSide(color: scheme.outlineVariant.withAlpha(120))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.school, color: scheme.onPrimary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SkulSphere',
                          style: textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      Text(config.role.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Text(
              config.title.toUpperCase(),
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: config.nav.length,
                itemBuilder: (context, index) {
                  final item = config.nav[index];
                  final selected = index == selectedIndex;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: ListTile(
                      dense: true,
                      selected: selected,
                      selectedTileColor: scheme.primary.withAlpha(28),
                      selectedColor: scheme.primary,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      leading: Icon(item.icon, size: 21),
                      title: Text(item.label,
                          style: TextStyle(
                              fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500)),
                      onTap: () => _selectItem(index, closeDrawer: isDrawer),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(bool isDesktop) {
    final scheme = Theme.of(context).colorScheme;
    final item = config.nav[selectedIndex];

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 24 : 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        border: Border(
            bottom: BorderSide(color: scheme.outlineVariant.withAlpha(120))),
      ),
      child: Row(
        children: [
          if (!isDesktop)
            IconButton(
              tooltip: 'Menu',
              icon: const Icon(Icons.menu),
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
            ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800)),
                if (isDesktop)
                  Text(config.title,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (isDesktop)
            SizedBox(
              width: 280,
              child: TextField(
                decoration: InputDecoration(
                  hintText: 'Search...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest.withAlpha(120),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          const SizedBox(width: 8),
          IconButton(
            tooltip:
            widget.isDark ? 'Switch to light mode' : 'Switch to dark mode',
            icon: Icon(widget.isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined),
            onPressed: widget.onThemeToggle,
          ),
          IconButton(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_none),
            onPressed: () {},
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Account options',
            onSelected: (value) async {
              if (value == 'switch') widget.onSwitchRole?.call();
              if (value == 'logout') await AuthService.instance.signOut();
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.user.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(widget.user.email,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              if (widget.onSwitchRole != null)
                const PopupMenuItem<String>(
                  value: 'switch',
                  child: Row(children: [
                    Icon(Icons.swap_horiz, size: 19),
                    SizedBox(width: 10),
                    Text('Switch role'),
                  ]),
                ),
              const PopupMenuItem<String>(
                value: 'logout',
                child: Row(children: [
                  Icon(Icons.logout, size: 19),
                  SizedBox(width: 10),
                  Text('Sign out'),
                ]),
              ),
            ],
            child: const CircleAvatar(
              radius: 17,
              child: Icon(Icons.person_outline, size: 19),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}