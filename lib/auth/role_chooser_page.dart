import 'package:flutter/material.dart';

import 'app_user.dart';
import 'auth_service.dart';
import 'user_role.dart';

/// Shown only when a user holds more than one role
/// (e.g. Teacher + Class Teacher, or DOS + Teacher).
class RoleChooserPage extends StatelessWidget {
  const RoleChooserPage({
    super.key,
    required this.user,
    required this.onSelected,
  });

  final AppUser user;
  final ValueChanged<UserRole> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Welcome, ${user.displayName}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Choose how you want to work today.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 22),
                for (final role in user.roles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        leading: Icon(role.icon, color: scheme.primary),
                        title: Text(role.label,
                            style:
                            const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => onSelected(role),
                      ),
                    ),
                  ),
                TextButton(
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