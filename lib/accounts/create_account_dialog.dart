import 'package:flutter/material.dart';

import '../auth/user_role.dart';
import 'account_service.dart';

/// Opens the "create account" dialog.
///
/// Platform owner adding a school admin:
///   showCreateAccountDialog(context,
///       organizationId: org.id,
///       organizationName: org.name,
///       allowedRoles: [UserRole.schoolAdmin]);
///
/// School admin adding staff / students / parents:
///   showCreateAccountDialog(context,
///       organizationId: myOrganizationId,
///       allowedRoles: [UserRole.teacher, UserRole.bursar, ...]);
Future<void> showCreateAccountDialog(
    BuildContext context, {
      required String organizationId,
      String? organizationName,
      required List<UserRole> allowedRoles,
    }) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CreateAccountDialog(
      organizationId: organizationId,
      organizationName: organizationName,
      allowedRoles: allowedRoles,
    ),
  );
}

class CreateAccountDialog extends StatefulWidget {
  const CreateAccountDialog({
    super.key,
    required this.organizationId,
    required this.allowedRoles,
    this.organizationName,
  });

  final String organizationId;
  final String? organizationName;
  final List<UserRole> allowedRoles;

  @override
  State<CreateAccountDialog> createState() => _CreateAccountDialogState();
}

class _CreateAccountDialogState extends State<CreateAccountDialog> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _studentId = TextEditingController();
  final _childIds = TextEditingController();

  late UserRole _role = widget.allowedRoles.first;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _studentId.dispose();
    _childIds.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final email = _email.text.trim();

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final result = await AccountService.createAccount(
        email: email,
        displayName: _name.text,
        role: _role,
        organizationId: widget.organizationId,
        studentId: _role == UserRole.student ? _studentId.text.trim() : null,
        childIds: _role == UserRole.parent
            ? _childIds.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList()
            : const [],
      );
      navigator.pop();
      messenger.showSnackBar(SnackBar(
        content: Text(result.emailSent
            ? 'Account created. A password-setup email was sent to $email.'
            : 'Account created, but the email could not be sent. Resend the invite later.'),
      ));
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not create the account. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(widget.organizationName == null
          ? 'Create account'
          : 'Create account · ${widget.organizationName}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'Enter the full name.'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || !_emailPattern.hasMatch(v.trim()))
                      ? 'Enter a valid email address.'
                      : null,
                ),
                if (widget.allowedRoles.length > 1) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<UserRole>(
                    value: _role,
                    decoration: const InputDecoration(
                      labelText: 'Role',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final r in widget.allowedRoles)
                        DropdownMenuItem(value: r, child: Text(r.label)),
                    ],
                    onChanged: (r) => setState(() => _role = r ?? _role),
                  ),
                ],
                if (_role == UserRole.student) ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _studentId,
                    decoration: const InputDecoration(
                      labelText: 'Student record ID',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter the student record ID.'
                        : null,
                  ),
                ],
                if (_role == UserRole.parent) ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _childIds,
                    decoration: const InputDecoration(
                      labelText: 'Children record IDs',
                      helperText: 'Separate several children with commas',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter at least one child record ID.'
                        : null,
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'They will receive an email to set their own password.',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      style: TextStyle(color: scheme.error, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Create account'),
        ),
      ],
    );
  }
}