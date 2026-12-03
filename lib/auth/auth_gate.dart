import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../shell/workspace_shell.dart';
import '../workspaces/workspaces.dart';
import 'app_user.dart';
import 'auth_service.dart';
import 'login_page.dart';
import 'role_chooser_page.dart';
import 'user_role.dart';

/// Single entry point after login:
///   signed out            -> LoginPage
///   signed in, no access  -> access-denied screen
///   one role              -> that role's workspace
///   several roles         -> role chooser, then workspace
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.isDark,
    required this.onThemeToggle,
  });

  final bool isDark;
  final VoidCallback onThemeToggle;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  // Created once. A new stream on every build would reset the StreamBuilder
  // to "waiting", tearing down and re-subscribing the profile stream below.
  late final Stream<User?> _authStream = AuthService.instance.authStateChanges;

  UserRole? _activeRole;
  String? _streamUid;
  Stream<AppUser?>? _profileStream;

  // Cached so rebuilds (e.g. theme toggle) don't re-subscribe and flicker.
  Stream<AppUser?> _profileFor(User user) {
    if (_streamUid != user.uid) {
      _streamUid = user.uid;
      _profileStream = AuthService.instance.profileStream(user);
    }
    return _profileStream!;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authStream,
      builder: (context, authSnap) {
        if (authSnap.connectionState == ConnectionState.waiting) {
          return const _Loading();
        }

        final user = authSnap.data;
        if (user == null) {
          _activeRole = null;
          _streamUid = null;
          _profileStream = null;
          return const LoginPage();
        }

        return StreamBuilder<AppUser?>(
          stream: _profileFor(user),
          builder: (context, profileSnap) {
            if (profileSnap.hasError) {
              return const _AccessDenied(
                message:
                'We could not load your profile. Check your connection '
                    'or Firestore rules, then try again.',
              );
            }
            if (profileSnap.connectionState == ConnectionState.waiting) {
              return const _Loading();
            }

            final profile = profileSnap.data;
            if (profile == null) {
              return const _AccessDenied(
                message: 'No SchoolSphere profile is linked to this account.',
              );
            }

            final blocked = profile.blockedReason;
            if (blocked != null) return _AccessDenied(message: blocked);

            final roles = profile.roles;
            final role = (_activeRole != null && roles.contains(_activeRole))
                ? _activeRole
                : (roles.length == 1 ? roles.first : null);

            if (role == null) {
              return RoleChooserPage(
                user: profile,
                onSelected: (r) => setState(() => _activeRole = r),
              );
            }

            return WorkspaceShell(
              key: ValueKey('${profile.uid}-${role.id}'),
              config: workspaceFor(role),
              user: profile,
              isDark: widget.isDark,
              onThemeToggle: widget.onThemeToggle,
              onSwitchRole: roles.length > 1
                  ? () => setState(() => _activeRole = null)
                  : null,
            );
          },
        );
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: CircularProgressIndicator()),
  );
}

class _AccessDenied extends StatelessWidget {
  const _AccessDenied({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: scheme.error),
                const SizedBox(height: 16),
                const Text('Access denied',
                    style:
                    TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: AuthService.instance.signOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}