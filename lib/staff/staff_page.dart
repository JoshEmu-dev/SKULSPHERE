// Save as: lib/staff/staff_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../accounts/account_service.dart';
import '../auth/user_role.dart';

/// Roles a school admin may assign. These must match your Firestore rules.
const _roles = <UserRole, String>{
  UserRole.teacher: 'Teacher',
  UserRole.classTeacher: 'Class teacher',
  UserRole.dos: 'Director of Studies',
  UserRole.bursar: 'Bursar',
};

const _genders = ['Male', 'Female', 'Other / prefer not to say'];
const _employmentTypes = ['Full time', 'Part time', 'Contract', 'Volunteer'];
final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Text fields on the form: key -> label.
const _labels = <String, String>{
  'fullName': 'Full name',
  'email': 'Email (used to sign in)',
  'phone': 'Phone',
  'nationalId': 'National ID / passport number',
  'address': 'Home address',
  'jobTitle': 'Job title',
  'department': 'Department',
  'qualifications': 'Qualifications',
  'emergencyName': 'Emergency contact name',
  'emergencyPhone': 'Emergency contact phone',
};
const _requiredKeys = {'fullName', 'email', 'phone'};

String _roleLabel(Object? name) {
  for (final e in _roles.entries) {
    if (e.key.name == name) return e.value;
  }
  return 'No role';
}

String _fmtDate(Object? v) {
  if (v is! Timestamp) return '';
  final d = v.toDate();
  return '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';
}

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

class StaffPage extends StatefulWidget {
  const StaffPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends State<StaffPage> {
  late final CollectionReference<Map<String, dynamic>> _staff =
  FirebaseFirestore.instance
      .collection('organizations')
      .doc(widget.organizationId)
      .collection('staff');
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream = _listen();

  String _search = '';
  bool _busy = false;

  Stream<QuerySnapshot<Map<String, dynamic>>> _listen() =>
      _staff.orderBy('fullName').snapshots();

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs one action at a time, so double clicks cannot repeat it.
  Future<void> _run(Future<void> Function() action, String failure) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _toast(e is AccountException ? e.message : '$failure $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openForm([_Doc? existing]) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StaffForm(existing: existing?.data()),
    );
    if (values == null) return;

    await _run(() async {
      final email = values['email'] as String;
      final same =
      await _staff.where('email', isEqualTo: email).limit(2).get();
      if (same.docs.any((d) => d.id != existing?.id)) {
        _toast('A staff member with that email already exists.');
        return;
      }

      if (existing != null) {
        await existing.reference.update({
          ...values,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        _toast('Staff member updated.');
        return;
      }

      // Save the details first, so nothing is lost if the login step fails.
      final ref = await _staff.add({
        ...values,
        'userId': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
      try {
        await _createLogin(ref, values);
      } catch (e) {
        final reason = e is AccountException ? e.message : '$e';
        _toast('Details saved, but the login step failed: $reason '
            'Use "Create login" to try again.');
      }
    }, 'Could not save the staff member.');
  }

  Future<void> _createLogin(
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> data,
      ) async {
    final email = data['email'] as String;
    final role =
    _roles.keys.firstWhere((r) => r.name == data['role']);

    // A login may already exist, e.g. if an earlier attempt stopped halfway.
    final existing = await FirebaseFirestore.instance
        .collection('users')
        .where('organizationId', isEqualTo: widget.organizationId)
        .where('email', isEqualTo: email)
        .limit(1)
        .get();

    if (existing.docs.isNotEmpty) {
      final roles = existing.docs.first.data()['roles'] as List? ?? const [];
      if (!roles.contains(role.name)) {
        _toast('That email already has a login with a different role.');
        return;
      }
      await ref.update({'userId': existing.docs.first.id});
      _toast('Existing login linked. Use "Resend setup email" if needed.');
      return;
    }

    final result = await AccountService.createAccount(
      email: email,
      displayName: data['fullName'] as String,
      role: role,
      organizationId: widget.organizationId,
    );
    await ref.update({'userId': result.uid});
    _toast(result.emailSent
        ? 'Login created. A password-setup email was sent to $email.'
        : 'Login created, but the email failed. Use "Resend setup email".');
  }

  Future<void> _resend(String email) => _run(() async {
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    _toast('Password-setup email requested for $email.');
  }, 'Could not send the email.');

  void _showDetails(Map<String, dynamic> d) {
    final rows = <String, String>{
      for (final e in _labels.entries) e.value: '${d[e.key] ?? ''}',
      'Email (used to sign in)': '${d['email'] ?? ''}',
      'Role': _roleLabel(d['role']),
      'Gender': '${d['gender'] ?? ''}',
      'Date of birth': _fmtDate(d['dateOfBirth']),
      'Employment type': '${d['employmentType'] ?? ''}',
      'Start date': _fmtDate(d['startDate']),
    };
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${d['fullName'] ?? ''}'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in rows.entries)
                  if (r.value.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: SelectableText('${r.key}: ${r.value}'),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Could not load staff: ${snapshot.error}',
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => setState(() => _stream = _listen()),
                child: const Text('Retry'),
              ),
            ]),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final all = snapshot.data!.docs;
        final q = _search.trim().toLowerCase();
        final shown = all.where((doc) {
          final d = doc.data();
          return '${d['fullName']} ${d['email']} ${_roleLabel(d['role'])}'
              .toLowerCase()
              .contains(q);
        }).toList();

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_busy) const LinearProgressIndicator(),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                Text('Staff (${all.length})',
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _openForm(),
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Add staff member'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                hintText: 'Search by name, email or role',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Text(all.isEmpty
                      ? 'No staff yet.'
                      : 'No staff match your search.'),
                ),
              )
            else
              for (final doc in shown) _tile(doc),
          ],
        );
      },
    );
  }

  Widget _tile(_Doc doc) {
    final d = doc.data();
    final hasLogin = d['userId'] != null;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        onTap: () => _showDetails(d),
        title: Text('${d['fullName'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${_roleLabel(d['role'])} · ${d['email'] ?? ''}\n'
            '${hasLogin ? 'Login created' : 'No login yet'}'),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          enabled: !_busy,
          onSelected: (action) {
            switch (action) {
              case 'view':
                _showDetails(d);
              case 'edit':
                _openForm(doc);
              case 'login':
                _run(() => _createLogin(doc.reference, d),
                    'Could not create the login.');
              case 'resend':
                _resend(d['email'] as String);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'view', child: Text('View details')),
            const PopupMenuItem(value: 'edit', child: Text('Edit details')),
            if (hasLogin)
              const PopupMenuItem(
                  value: 'resend', child: Text('Resend setup email'))
            else
              const PopupMenuItem(
                  value: 'login', child: Text('Create login')),
          ],
        ),
      ),
    );
  }
}

class _StaffForm extends StatefulWidget {
  const _StaffForm({this.existing});

  final Map<String, dynamic>? existing;

  @override
  State<_StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends State<_StaffForm> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> c = {
    for (final k in _labels.keys)
      k: TextEditingController(text: '${widget.existing?[k] ?? ''}'),
  };

  String? _role, _gender;
  String _employment = _employmentTypes.first;
  DateTime? _dob, _start;

  /// Email and role are fixed once the login exists.
  bool get _locked => widget.existing?['userId'] != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (_roles.keys.any((r) => r.name == e?['role'])) {
      _role = e!['role'] as String;
    }
    if (_genders.contains(e?['gender'])) _gender = e!['gender'] as String;
    if (_employmentTypes.contains(e?['employmentType'])) {
      _employment = e!['employmentType'] as String;
    }
    _dob = (e?['dateOfBirth'] as Timestamp?)?.toDate();
    _start = (e?['startDate'] as Timestamp?)?.toDate();
  }

  @override
  void dispose() {
    for (final controller in c.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop<Map<String, dynamic>>(context, {
      for (final e in c.entries) e.key: e.value.text.trim(),
      'email': c['email']!.text.trim().toLowerCase(),
      'role': _role,
      'gender': _gender,
      'employmentType': _employment,
      'dateOfBirth': _dob == null ? null : Timestamp.fromDate(_dob!),
      'startDate': _start == null ? null : Timestamp.fromDate(_start!),
    });
  }

  InputDecoration _decoration(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder());

  Widget _pad(Widget child) =>
      Padding(padding: const EdgeInsets.only(bottom: 12), child: child);

  Widget _field(String key) {
    final required = _requiredKeys.contains(key);
    return _pad(TextFormField(
      controller: c[key],
      readOnly: key == 'email' && _locked,
      keyboardType: key == 'email'
          ? TextInputType.emailAddress
          : key.toLowerCase().contains('phone')
          ? TextInputType.phone
          : null,
      decoration:
      _decoration(required ? '${_labels[key]} *' : _labels[key]!),
      validator: (v) {
        final value = v?.trim() ?? '';
        if (required && value.isEmpty) return 'Required';
        if (key == 'email' && !_emailPattern.hasMatch(value)) {
          return 'Enter a valid email address';
        }
        return null;
      },
    ));
  }

  Widget _date(String label, DateTime? value, DateTime first, DateTime last,
      ValueChanged<DateTime> onPicked) {
    return _pad(InkWell(
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? (now.isAfter(last) ? last : now),
          firstDate: first,
          lastDate: last,
        );
        if (picked != null && mounted) setState(() => onPicked(picked));
      },
      child: InputDecorator(
        decoration: _decoration(label).copyWith(
            suffixIcon: const Icon(Icons.calendar_today_outlined)),
        child: Text(value == null
            ? 'Select date'
            : _fmtDate(Timestamp.fromDate(value))),
      ),
    ));
  }

  Widget _heading(String text) => _pad(Align(
    alignment: Alignment.centerLeft,
    child:
    Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
  ));

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Add staff member'
          : 'Edit staff member'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
          child: Form(
            key: _formKey,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _heading('Personal details'),
              _field('fullName'),
              _field('email'),
              _field('phone'),
              _pad(DropdownButtonFormField<String>(
                value: _gender,
                decoration: _decoration('Gender'),
                items: [
                  for (final g in _genders)
                    DropdownMenuItem(value: g, child: Text(g)),
                ],
                onChanged: (v) => setState(() => _gender = v),
              )),
              _date('Date of birth', _dob, DateTime(1930), now,
                      (d) => _dob = d),
              _field('nationalId'),
              _field('address'),
              _heading('Role and employment'),
              _pad(DropdownButtonFormField<String>(
                value: _role,
                decoration: _decoration('System role *').copyWith(
                    helperText: _locked
                        ? 'Fixed once the login is created'
                        : 'Controls what they can access'),
                items: [
                  for (final r in _roles.entries)
                    DropdownMenuItem(
                        value: r.key.name, child: Text(r.value)),
                ],
                onChanged:
                _locked ? null : (v) => setState(() => _role = v),
                validator: (v) => v == null ? 'Required' : null,
              )),
              _field('jobTitle'),
              _field('department'),
              _pad(DropdownButtonFormField<String>(
                value: _employment,
                decoration: _decoration('Employment type'),
                items: [
                  for (final t in _employmentTypes)
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) =>
                    setState(() => _employment = v ?? _employment),
              )),
              _date('Start date', _start, DateTime(1970),
                  DateTime(now.year + 2), (d) => _start = d),
              _field('qualifications'),
              _heading('Emergency contact'),
              _field('emergencyName'),
              _field('emergencyPhone'),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: _save,
            child: Text(widget.existing == null
                ? 'Save and create login'
                : 'Save changes')),
      ],
    );
  }
}