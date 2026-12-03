// Save as: lib/admissions/admissions_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../students/students_page.dart'
    show
    Guardian,
    SchoolClass,
    StudentStatus,
    formatAdmission,
    studentGenders,
    studentResidences,
    guardianRelationships;

/// The stages an application moves through.
enum AdmissionStatus {
  applied('Applied', Colors.blue),
  interview('Interview', Colors.orange),
  offered('Offered', Colors.purple),
  enrolled('Enrolled', Colors.green),
  rejected('Rejected', Colors.red);

  const AdmissionStatus(this.label, this.color);
  final String label;
  final Color color;

  /// The normal next step, or null if the application is finished.
  AdmissionStatus? get next => switch (this) {
    applied => interview,
    interview => offered,
    offered => enrolled,
    enrolled || rejected => null,
  };

  static AdmissionStatus parse(Object? value) => values.firstWhere(
        (s) => s.name == value,
    orElse: () => applied,
  );
}

class Application {
  const Application(this.id, this.data);

  final String id;
  final Map<String, dynamic> data;

  String text(String key) => (data[key] as String?) ?? '';

  DateTime? get dateOfBirth {
    final v = data['dateOfBirth'];
    return v is Timestamp ? v.toDate() : null;
  }

  // 'studentName' is what the first version of this page saved.
  String get studentName =>
      text('fullName').isNotEmpty ? text('fullName') : text('studentName');

  String get className =>
      text('className').isEmpty ? 'No class chosen' : text('className');

  Guardian get guardian {
    final list = data['guardians'] as List?;
    if (list != null && list.isNotEmpty) {
      return Guardian.fromMap(list.first as Map);
    }
    return Guardian(
      name: text('guardianName'),
      relationship: 'Guardian',
      phone: text('guardianPhone'),
    );
  }

  AdmissionStatus get status => AdmissionStatus.parse(data['status']);

  /// True when everything the Students page requires has been filled in.
  bool get readyToEnrol =>
      text('firstName').isNotEmpty &&
          text('lastName').isNotEmpty &&
          text('gender').isNotEmpty &&
          dateOfBirth != null;

  factory Application.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
      Application(doc.id, doc.data());
}

class AdmissionsPage extends StatefulWidget {
  const AdmissionsPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<AdmissionsPage> createState() => _AdmissionsPageState();
}

class _AdmissionsPageState extends State<AdmissionsPage> {
  late final CollectionReference<Map<String, dynamic>> _collection;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream;
  late final DocumentReference<Map<String, dynamic>> _org;
  bool _enrolling = false;

  AdmissionStatus? _filter; // null means "All"
  String _search = '';

  @override
  void initState() {
    super.initState();
    // Change this path if your school data is stored somewhere else.
    _org = FirebaseFirestore.instance
        .collection('organizations')
        .doc(widget.organizationId);
    _collection = _org.collection('admissions');
    _stream = _listen();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _listen() =>
      _collection.orderBy('createdAt', descending: true).snapshots();

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  /// Adds a new application, or edits [existing].
  Future<void> _openForm([Application? existing]) async {
    final List<SchoolClass> classes;
    try {
      final snap = await _org.collection('classes').orderBy('name').get();
      classes = [
        for (final d in snap.docs)
          SchoolClass(d.id, (d.data()['name'] as String?) ?? ''),
      ];
    } catch (e) {
      _showMessage('Could not load classes: $e');
      return;
    }
    if (!mounted) return;

    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ApplicationForm(existing: existing, classes: classes),
    );
    if (values == null) return;
    try {
      if (existing == null) {
        await _collection.add({
          ...values,
          'status': AdmissionStatus.applied.name,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        await _collection.doc(existing.id).update({
          ...values,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      _showMessage('Application saved');
    } catch (e) {
      _showMessage('Could not save the application: $e');
    }
  }

  /// Creates the student record, issues the admission number and marks the
  /// application as enrolled in ONE transaction: all happen, or none do.
  Future<void> _enrol(Application a) async {
    if (_enrolling) return;
    _enrolling = true;

    final applicationRef = _collection.doc(a.id);
    // Same ID as the application, so one application = one student.
    final studentRef = _org.collection('students').doc(a.id);
    final counterRef = _org.collection('counters').doc('admissions');
    final year = DateTime.now().year;

    try {
      final number =
      await FirebaseFirestore.instance.runTransaction<String?>((tx) async {
        final latest = await tx.get(applicationRef);
        final d = latest.data();
        if (d == null || d['status'] != AdmissionStatus.offered.name) {
          return null; // already enrolled or changed by someone else
        }
        final counter = await tx.get(counterRef);
        final next =
            ((counter.data()?['y$year'] as num?)?.toInt() ?? 0) + 1;
        final number = formatAdmission(year, next);

        String t(String k) => (d[k] as String?) ?? '';

        tx.set(counterRef, {'y$year': next}, SetOptions(merge: true));
        tx.set(studentRef, {
          for (final k in const [
            'firstName', 'lastName', 'otherNames', 'fullName',
            'fullNameLower', 'gender', 'nationality', 'residence',
            'previousSchool', 'className', 'address', 'medicalNotes',
            'emergencyName', 'emergencyPhone',
          ])
            k: t(k),
          // Not collected at admission. Add them on the Students page.
          'homeLanguage': '',
          'email': '',
          'passportNumber': '',
          'visaExpiry': null,
          'dateOfBirth': d['dateOfBirth'],
          'classId': d['classId'],
          'guardians': d['guardians'] ?? [],
          'enrolmentDate': Timestamp.now(),
          'admissionNumber': number,
          'status': StudentStatus.active.name,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        tx.update(applicationRef, {
          'status': AdmissionStatus.enrolled.name,
          'studentId': studentRef.id,
          'admissionNumber': number,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return number;
      });
      _showMessage(number == null
          ? 'This application has already changed. Nothing was added.'
          : '${a.studentName} enrolled. Admission no. $number');
    } catch (e) {
      _showMessage('Could not enrol the student: $e');
    } finally {
      _enrolling = false;
    }
  }

  Future<void> _setStatus(Application a, AdmissionStatus status) async {
    if (status == AdmissionStatus.enrolled && !a.readyToEnrol) {
      _showMessage('Add the missing student details first, then enrol.');
      await _openForm(a);
      return;
    }
    // Final decisions are confirmed first, to avoid accidental clicks.
    if (status.next == null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Mark as ${status.label}?'),
          content: Text(a.studentName),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirm')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (status == AdmissionStatus.enrolled) {
      await _enrol(a);
      return;
    }
    try {
      await _collection.doc(a.id).update({
        'status': status.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _showMessage('Could not update the application: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Could not load applications'),
              const SizedBox(height: 8),
              Text('${snapshot.error}', textAlign: TextAlign.center),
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

        final all = snapshot.data!.docs.map(Application.fromDoc).toList();
        final query = _search.trim().toLowerCase();
        final shown = all
            .where((a) =>
        (_filter == null || a.status == _filter) &&
            (a.studentName.toLowerCase().contains(query) ||
                a.guardian.name.toLowerCase().contains(query)))
            .toList();

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _header(context),
            const SizedBox(height: 20),
            TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                hintText: 'Search by student or guardian',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _filterChip(null, 'All', all.length),
              for (final s in AdmissionStatus.values)
                _filterChip(
                    s, s.label, all.where((a) => a.status == s).length),
            ]),
            const SizedBox(height: 16),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Text(all.isEmpty
                      ? 'No applications yet. Click "New application" to add one.'
                      : 'No applications match your search or filter.'),
                ),
              )
            else
              for (final a in shown) _tile(a),
          ],
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        Text('Admissions',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800)),
        FilledButton.icon(
          onPressed: () => _openForm(),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New application'),
        ),
      ],
    );
  }

  Widget _filterChip(AdmissionStatus? status, String label, int count) {
    return ChoiceChip(
      label: Text('$label ($count)'),
      selected: _filter == status,
      onSelected: (_) => setState(() => _filter = status),
    );
  }

  Widget _tile(Application a) {
    final next = a.status.next;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        title: Text(a.studentName,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
            '${a.className}${a.text('admissionNumber').isEmpty ? '' : ' · No. ${a.text('admissionNumber')}'}\n'
                '${a.guardian.name} · ${a.guardian.phone}'),
        isThreeLine: true,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(a.status.label,
              style: TextStyle(
                  color: a.status.color, fontWeight: FontWeight.w700)),
          if (next != null)
            IconButton(
              tooltip: 'Edit application',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => _openForm(a),
            ),
          if (next != null)
            PopupMenuButton<AdmissionStatus>(
              tooltip: 'Change status',
              onSelected: (s) => _setStatus(a, s),
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: next, child: Text(next == AdmissionStatus.enrolled
                    ? 'Enrol student'
                    : 'Move to ${next.label}')),
                const PopupMenuItem(
                    value: AdmissionStatus.rejected, child: Text('Reject')),
              ],
            )
          else
            const SizedBox(width: 48),
        ]),
      ),
    );
  }
}

class _ApplicationForm extends StatefulWidget {
  const _ApplicationForm({required this.existing, required this.classes});

  final Application? existing;
  final List<SchoolClass> classes;

  @override
  State<_ApplicationForm> createState() => _ApplicationFormState();
}

class _ApplicationFormState extends State<_ApplicationForm> {
  static const _keys = [
    'firstName', 'lastName', 'otherNames', 'nationality', 'previousSchool',
    'address', 'medicalNotes', 'emergencyName', 'emergencyPhone',
  ];

  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> c;
  late final TextEditingController _guardianName, _guardianPhone, _guardianEmail;

  String? _gender;
  String _residence = studentResidences.first;
  String _relationship = guardianRelationships.first;
  String? _classId;
  DateTime? _dob;
  String? _dobError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    c = {
      for (final k in _keys) k: TextEditingController(text: e?.text(k) ?? ''),
    };
    final g = e?.guardian;
    _guardianName = TextEditingController(text: g?.name ?? '');
    _guardianPhone = TextEditingController(text: g?.phone ?? '');
    _guardianEmail = TextEditingController(text: g?.email ?? '');
    if (g != null && guardianRelationships.contains(g.relationship)) {
      _relationship = g.relationship;
    }
    final gender = e?.text('gender');
    if (studentGenders.contains(gender)) _gender = gender;
    final residence = e?.text('residence') ?? '';
    if (studentResidences.contains(residence)) _residence = residence;
    final classId = e?.data['classId'];
    if (widget.classes.any((x) => x.id == classId)) {
      _classId = classId as String;
    }
    _dob = e?.dateOfBirth;
  }

  @override
  void dispose() {
    for (final controller in c.values) {
      controller.dispose();
    }
    _guardianName.dispose();
    _guardianPhone.dispose();
    _guardianEmail.dispose();
    super.dispose();
  }

  void _save() {
    final valid = _formKey.currentState!.validate();
    setState(() => _dobError = _dob == null ? 'Required' : null);
    if (!valid || _dob == null) return;

    String t(String k) => c[k]!.text.trim();
    final fullName = [t('firstName'), t('otherNames'), t('lastName')]
        .where((s) => s.isNotEmpty)
        .join(' ');
    var className = '';
    for (final x in widget.classes) {
      if (x.id == _classId) className = x.name;
    }
    // Keep any extra guardians already saved on the application.
    final others =
    (widget.existing?.data['guardians'] as List? ?? const []).skip(1);

    Navigator.pop<Map<String, dynamic>>(context, {
      for (final k in _keys) k: t(k),
      'fullName': fullName,
      'fullNameLower': fullName.toLowerCase(),
      'gender': _gender,
      'dateOfBirth': Timestamp.fromDate(_dob!),
      'residence': _residence,
      'classId': _classId,
      'className': className,
      'guardians': [
        Guardian(
          name: _guardianName.text.trim(),
          relationship: _relationship,
          phone: _guardianPhone.text.trim(),
          email: _guardianEmail.text.trim().toLowerCase(),
        ).toMap(),
        ...others,
      ],
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 10),
      firstDate: DateTime(1990),
      lastDate: now,
    );
    if (picked != null && mounted) {
      setState(() {
        _dob = picked;
        _dobError = null;
      });
    }
  }

  Widget _pad(Widget child) =>
      Padding(padding: const EdgeInsets.only(bottom: 12), child: child);

  InputDecoration _decoration(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder());

  Widget _field(TextEditingController controller, String label,
      {bool required = false, TextInputType? keyboard, int lines = 1}) {
    return _pad(TextFormField(
      controller: controller,
      keyboardType: keyboard,
      maxLines: lines,
      decoration: _decoration(required ? '$label *' : label),
      validator: (v) =>
      required && (v == null || v.trim().isEmpty) ? 'Required' : null,
    ));
  }

  Widget _dropdown(String label, String? value, List<String> options,
      ValueChanged<String?> onChanged,
      {bool required = false}) {
    return _pad(DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      decoration: _decoration(required ? '$label *' : label),
      items: [
        for (final o in options) DropdownMenuItem(value: o, child: Text(o)),
      ],
      onChanged: onChanged,
      validator: (v) => required && v == null ? 'Required' : null,
    ));
  }

  Widget _heading(String text) => _pad(Align(
    alignment: Alignment.centerLeft,
    child:
    Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
  ));

  @override
  Widget build(BuildContext context) {
    final dob = _dob;
    return AlertDialog(
      title: Text(
          widget.existing == null ? 'New application' : 'Edit application'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
          child: Form(
            key: _formKey,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // Shows the old single-name value while an old record is fixed.
              if (widget.existing != null &&
                  widget.existing!.text('firstName').isEmpty)
                _pad(Text('Saved name: ${widget.existing!.studentName}')),
              _heading('Student'),
              _field(c['firstName']!, 'First name', required: true),
              _field(c['lastName']!, 'Last name', required: true),
              _field(c['otherNames']!, 'Other names'),
              _pad(InkWell(
                onTap: _pickDate,
                child: InputDecorator(
                  decoration: _decoration('Date of birth *').copyWith(
                    errorText: _dobError,
                    suffixIcon: const Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(dob == null
                      ? 'Select date'
                      : MaterialLocalizations.of(context).formatCompactDate(dob)),
                ),
              )),
              _dropdown('Gender', _gender, studentGenders,
                      (v) => setState(() => _gender = v),
                  required: true),
              _field(c['nationality']!, 'Nationality'),

              _heading('School'),
              _pad(DropdownButtonFormField<String?>(
                value: _classId,
                isExpanded: true,
                decoration: _decoration('Class applying for'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Not decided')),
                  for (final x in widget.classes)
                    DropdownMenuItem<String?>(
                        value: x.id, child: Text(x.name)),
                ],
                onChanged: (v) => setState(() => _classId = v),
              )),
              _dropdown('Residence', _residence, studentResidences,
                      (v) => setState(() => _residence = v ?? _residence)),
              _field(c['previousSchool']!, 'Previous school'),

              _heading('Parent / guardian'),
              _field(_guardianName, 'Full name', required: true),
              _dropdown(
                  'Relationship',
                  _relationship,
                  guardianRelationships,
                      (v) => setState(() => _relationship = v ?? _relationship)),
              _field(_guardianPhone, 'Phone',
                  required: true, keyboard: TextInputType.phone),
              _field(_guardianEmail, 'Email',
                  keyboard: TextInputType.emailAddress),
              _field(c['address']!, 'Home address', lines: 2),

              _heading('Health & emergency'),
              _field(c['medicalNotes']!, 'Medical notes / allergies',
                  lines: 2),
              _field(c['emergencyName']!, 'Emergency contact name'),
              _field(c['emergencyPhone']!, 'Emergency contact phone',
                  keyboard: TextInputType.phone),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}