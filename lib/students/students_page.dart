import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../accounts/account_service.dart';
import '../auth/user_role.dart';
import '../marks/student_marks_view.dart';
import '../shared/widgets.dart';

// -----------------------------------------------------------------------------
// 1. SETTINGS  (edit these lists freely)
// -----------------------------------------------------------------------------
const _admissionPrefix = 'STU';
const _admissionDigits = 4;

String formatAdmission(int year, int sequence) {
  final seq = sequence.toString().padLeft(_admissionDigits, '0');
  return _admissionPrefix.isEmpty
      ? '$year-$seq'
      : '$_admissionPrefix-$year-$seq';
}

const studentGenders = ['Male', 'Female', 'Other / prefer not to say'];
const studentResidences = ['Day scholar', 'Boarder'];
const guardianRelationships = [
  'Mother',
  'Father',
  'Guardian',
  'Grandparent',
  'Sibling',
  'Other',
];
const _dismissReasons = [
  'Disciplinary',
  'Non-payment of fees',
  'Academic',
  'Transferred to another school',
  'Relocated',
  'Other',
];

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _fmtDate(DateTime? d) => d == null
    ? '—'
    : '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

int? _ageOf(DateTime? dob) {
  if (dob == null) return null;
  final now = DateTime.now();
  var age = now.year - dob.year;
  if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
    age--;
  }
  return age;
}

// -----------------------------------------------------------------------------
// 2. MODELS
// -----------------------------------------------------------------------------
enum StudentStatus { active, dismissed, graduated, withdrawn }

extension on StudentStatus {
  String get label => name[0].toUpperCase() + name.substring(1);

  Color get color => switch (this) {
    StudentStatus.active => Colors.green,
    StudentStatus.dismissed => Colors.red,
    StudentStatus.graduated => Colors.blue,
    StudentStatus.withdrawn => Colors.orange,
  };
}

class Guardian {
  Guardian({
    required this.name,
    this.relationship = 'Mother',
    this.phone = '',
    this.email = '',
    this.userId,
  });

  final String name;
  final String relationship;
  final String phone;
  final String email;
  final String? userId; // set once the guardian has a parent-portal login

  factory Guardian.fromMap(Map<dynamic, dynamic> m) => Guardian(
    name: (m['name'] ?? '').toString(),
    relationship: (m['relationship'] ?? 'Guardian').toString(),
    phone: (m['phone'] ?? '').toString(),
    email: (m['email'] ?? '').toString(),
    userId: m['userId'] as String?,
  );

  Map<String, dynamic> toMap() => {
    'name': name,
    'relationship': relationship,
    'phone': phone,
    'email': email,
    'userId': userId,
  };

  Guardian withUser(String uid) => Guardian(
    name: name,
    relationship: relationship,
    phone: phone,
    email: email,
    userId: uid,
  );
}

class SchoolClass {
  SchoolClass(this.id, this.name);

  final String id;
  final String name;
}

class StudentRecord {
  StudentRecord(this.id, this.data);

  factory StudentRecord.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      StudentRecord(doc.id, doc.data() ?? {});

  final String id;
  final Map<String, dynamic> data;

  String text(String key) => (data[key] as String?) ?? '';

  DateTime? date(String key) {
    final v = data[key];
    return v is Timestamp ? v.toDate() : null;
  }

  String get fullName {
    final stored = text('fullName');
    if (stored.isNotEmpty) return stored;
    return [text('firstName'), text('otherNames'), text('lastName')]
        .where((s) => s.isNotEmpty)
        .join(' ');
  }

  String get admissionNumber => text('admissionNumber');
  String? get classId => data['classId'] as String?;
  String? get userId => data['userId'] as String?; // student's own login

  StudentStatus get status => StudentStatus.values.firstWhere(
        (s) => s.name == data['status'],
    orElse: () => StudentStatus.active,
  );

  List<Guardian> get guardians => [
    for (final g in (data['guardians'] as List? ?? const []))
      Guardian.fromMap(g as Map),
  ];
}

// -----------------------------------------------------------------------------
// 3. PAGE
// -----------------------------------------------------------------------------
class StudentsPage extends StatefulWidget {
  const StudentsPage({
    super.key,
    required this.organizationId,
    this.readOnly = false,
  });

  final String organizationId;

  /// true = view only (for DOS, teachers...). false = School Admin.
  final bool readOnly;

  @override
  State<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends State<StudentsPage> {
  late final _org = FirebaseFirestore.instance
      .collection('organizations')
      .doc(widget.organizationId);
  late final CollectionReference<Map<String, dynamic>> _students =
  _org.collection('students');
  late final CollectionReference<Map<String, dynamic>> _classesRef =
  _org.collection('classes');
  late final DocumentReference<Map<String, dynamic>> _admissionCounter =
  _org.collection('counters').doc('admissions');
  final _users = FirebaseFirestore.instance.collection('users');
  final _searchController = TextEditingController();

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _studentsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _classesSub;

  List<StudentRecord> students = [];
  List<SchoolClass> classes = [];
  bool _loading = true;
  bool _busy = false;
  String? _loadError;

  String _query = '';
  String _statusFilter = 'All';
  String _classFilter = 'All';

  @override
  void initState() {
    super.initState();

    _studentsSub = _students.orderBy('fullNameLower').snapshots().listen(
          (snap) {
        if (!mounted) return;
        setState(() {
          students = snap.docs.map(StudentRecord.fromDoc).toList();
          _loading = false;
          _loadError = null;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _loadError =
          'Could not load students. Check your connection and Firestore rules.';
        });
      },
    );

    _classesSub = _classesRef.orderBy('name').snapshots().listen(
          (snap) {
        if (!mounted) return;
        setState(() {
          classes = [
            for (final d in snap.docs)
              SchoolClass(d.id, (d.data()['name'] as String?) ?? ''),
          ];
          if (_classFilter != 'All' &&
              _classFilter != 'Unassigned' &&
              !classes.any((c) => c.id == _classFilter)) {
            _classFilter = 'All';
          }
        });
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _studentsSub?.cancel();
    _classesSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- helpers
  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, String> get _classNames => {for (final c in classes) c.id: c.name};

  String _classLabel(StudentRecord s) {
    final live = _classNames[s.classId];
    if (live != null) return live;
    return 'Unassigned';
  }

  List<StudentRecord> get _filtered {
    final q = _query.trim().toLowerCase();
    return students.where((s) {
      final matchesQuery = q.isEmpty ||
          s.fullName.toLowerCase().contains(q) ||
          s.admissionNumber.toLowerCase().contains(q) ||
          _classLabel(s).toLowerCase().contains(q) ||
          s.guardians.any((g) => g.name.toLowerCase().contains(q));

      final matchesStatus =
          _statusFilter == 'All' || s.status.name == _statusFilter.toLowerCase();

      final assigned = s.classId != null && _classNames.containsKey(s.classId);
      final matchesClass = _classFilter == 'All' ||
          (_classFilter == 'Unassigned' ? !assigned : s.classId == _classFilter);

      return matchesQuery && matchesStatus && matchesClass;
    }).toList();
  }

  int _count(StudentStatus status) =>
      students.where((s) => s.status == status).length;

  int get _unassignedCount => students
      .where((s) =>
  s.status == StudentStatus.active &&
      (s.classId == null || !_classNames.containsKey(s.classId)))
      .length;

  Future<void> _run(Future<void> Function() action, String failure) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _toast(e is AccountException ? e.message : failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- actions

  /// Creates the student and generates the admission number in ONE Firestore
  /// transaction, so two admins saving at the same moment can never receive
  /// the same number. Returns the generated admission number.
  Future<String> _createStudent(Map<String, dynamic> data) {
    final year = DateTime.now().year;
    final studentRef = _students.doc();

    return FirebaseFirestore.instance.runTransaction<String>((tx) async {
      final snap = await tx.get(_admissionCounter);
      final last = (snap.data()?['y$year'] as num?)?.toInt() ?? 0;
      final next = last + 1;
      final number = formatAdmission(year, next);

      tx.set(_admissionCounter, {'y$year': next}, SetOptions(merge: true));
      tx.set(studentRef, {
        ...data,
        'admissionNumber': number,
        'status': StudentStatus.active.name,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return number;
    });
  }

  Future<void> _openForm({StudentRecord? existing}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _StudentFormPage(
          existing: existing,
          classes: classes,
          onSave: (data) async {
            try {
              if (existing == null) {
                final number = await _createStudent(data);
                _toast('Student added. Admission no. $number');
              } else {
                await _students.doc(existing.id).update(data);
                _toast('Student updated.');
              }
              return null;
            } catch (_) {
              return 'Could not save. Check your connection and permissions.';
            }
          },
        ),
      ),
    );
  }

  Future<void> _changeClass(StudentRecord s) async {
    String? selected = _classNames.containsKey(s.classId) ? s.classId : null;

    final result = await showDialog<({bool ok, String? classId})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Assign class · ${s.fullName}'),
          content: SizedBox(
            width: 380,
            child: DropdownButtonFormField<String?>(
              value: selected,
              decoration: const InputDecoration(
                labelText: 'Class',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<String?>(
                    value: null, child: Text('Unassigned')),
                for (final c in classes)
                  DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setLocal(() => selected = v),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, (ok: false, classId: null)),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, (ok: true, classId: selected)),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !result.ok) return;
    await _run(() async {
      await _students.doc(s.id).update({
        'classId': result.classId,
        'className': result.classId == null ? '' : _classNames[result.classId],
      });
      _toast('Class updated.');
    }, 'Could not update the class.');
  }

  Future<void> _dismiss(StudentRecord s) async {
    final result = await showDialog<({String reason, String notes})>(
      context: context,
      builder: (_) => _DismissDialog(studentName: s.fullName),
    );
    if (result == null) return;

    await _run(() async {
      await _students.doc(s.id).update({
        'status': StudentStatus.dismissed.name,
        'dismissalReason': result.reason,
        'dismissalNotes': result.notes,
        'dismissedAt': Timestamp.now(),
      });
      _toast('${s.fullName} has been dismissed. Records are kept.');
    }, 'Could not dismiss the student.');
  }

  Future<void> _reinstate(StudentRecord s) async {
    await _run(() async {
      await _students.doc(s.id).update({
        'status': StudentStatus.active.name,
        'dismissalReason': FieldValue.delete(),
        'dismissalNotes': FieldValue.delete(),
        'dismissedAt': FieldValue.delete(),
      });
      _toast('${s.fullName} has been reinstated.');
    }, 'Could not reinstate the student.');
  }

  Future<void> _delete(StudentRecord s) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Delete student permanently?'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This permanently deletes ${s.fullName} and cannot be undone. '
                      'Marks, attendance, invoices and portal logins linked to this '
                      'student are not removed automatically.\n\n'
                      'The admission number ${s.admissionNumber} is never reused.\n\n'
                      'If the student has simply left the school, use Dismiss instead '
                      'so their history is kept.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  onChanged: (_) => setLocal(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Type DELETE to confirm',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: controller.text.trim() == 'DELETE'
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Delete permanently'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (confirmed != true) return;

    await _run(() async {
      await _students.doc(s.id).delete();
      _toast('${s.fullName} deleted.');
    }, 'Could not delete the student.');
  }

  /// Gives a guardian a Parent Portal login (or links an existing parent login
  /// in this school to this child) and emails them a password-setup link.
  Future<void> _giveParentAccess(StudentRecord s, int index) async {
    final guardians = s.guardians;
    final g = guardians[index];
    final email = g.email.trim().toLowerCase();

    await _run(() async {
      String uid;
      var emailSent = true;

      final existing = await _users
          .where('organizationId', isEqualTo: widget.organizationId)
          .where('email', isEqualTo: email)
          .limit(1)
          .get();

      if (existing.docs.isNotEmpty) {
        final doc = existing.docs.first;
        final roles = (doc.data()['roles'] as List? ?? const []);
        if (!roles.contains('parent')) {
          _toast('That email already belongs to a non-parent account.');
          return;
        }
        uid = doc.id;
        await doc.reference.update({
          'childIds': FieldValue.arrayUnion([s.id]),
        });
      } else {
        final result = await AccountService.createAccount(
          email: email,
          displayName: g.name,
          role: UserRole.parent,
          organizationId: widget.organizationId,
          childIds: [s.id],
        );
        uid = result.uid;
        emailSent = result.emailSent;
      }

      guardians[index] = g.withUser(uid);
      await _students.doc(s.id).update({
        'guardians': guardians.map((x) => x.toMap()).toList(),
      });

      _toast(existing.docs.isNotEmpty
          ? '${g.name} can now see ${s.fullName} in their existing parent login.'
          : emailSent
          ? 'Parent login created. A password-setup email was sent to $email.'
          : 'Parent login created, but the email could not be sent.');
    }, 'Could not create the parent login.');
  }

  /// Gives the student their own Student Portal login.
  Future<void> _giveStudentAccess(StudentRecord s) async {
    final email = s.text('email').trim().toLowerCase();
    await _run(() async {
      final result = await AccountService.createAccount(
        email: email,
        displayName: s.fullName,
        role: UserRole.student,
        organizationId: widget.organizationId,
        studentId: s.id,
      );
      await _students.doc(s.id).update({'userId': result.uid});
      _toast(result.emailSent
          ? 'Student login created. A password-setup email was sent to $email.'
          : 'Student login created, but the email could not be sent.');
    }, 'Could not create the student login.');
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.of(context).size.width;

    return SingleChildScrollView(
      padding: EdgeInsets.all(width < 600 ? 4 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          _buildHeader(theme),
          const SizedBox(height: 20),
          _buildStats(),
          const SizedBox(height: 22),
          _buildListCard(theme, width),
        ],
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 650;

      final title = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Students',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            'Enrol students, assign classes, link parents and manage records.',
            style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      );

      final buttons = widget.readOnly
          ? const <Widget>[]
          : [
        FilledButton.icon(
          onPressed: _busy ? null : () => _openForm(),
          icon: const Icon(Icons.person_add_alt_1, size: 19),
          label: const Text('Add student'),
        ),
      ];

      if (compact) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            if (buttons.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 10, children: buttons),
            ],
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: title),
          for (final b in buttons) ...[const SizedBox(width: 10), b],
        ],
      );
    });
  }

  Widget _buildStats() {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final columns = w >= 1100 ? 4 : (w >= 640 ? 2 : 1);
      const gap = 16.0;
      final cardWidth = (w - gap * (columns - 1)) / columns;

      final cards = [
        StatCard(
            label: 'Total students',
            value: '${students.length}',
            icon: Icons.school_outlined,
            note: 'All records'),
        StatCard(
            label: 'Active',
            value: '${_count(StudentStatus.active)}',
            icon: Icons.check_circle_outline,
            note: 'Currently enrolled'),
        StatCard(
            label: 'Unassigned',
            value: '$_unassignedCount',
            icon: Icons.help_outline,
            note: 'Active, no class yet'),
        StatCard(
            label: 'Dismissed',
            value: '${_count(StudentStatus.dismissed)}',
            icon: Icons.block_outlined,
            note: 'Records kept'),
      ];

      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final c in cards) SizedBox(width: cardWidth, child: c)],
      );
    });
  }

  Widget _buildListCard(ThemeData theme, double width) {
    final compact = width < 1000;
    final list = _filtered;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: compact ? double.infinity : 300,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search name, admission no., class, parent...',
                      prefixIcon: const Icon(Icons.search, size: 19),
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9)),
                    ),
                  ),
                ),
                SizedBox(
                  width: compact ? double.infinity : 170,
                  child: DropdownButtonFormField<String>(
                    value: _statusFilter,
                    decoration: InputDecoration(
                      labelText: 'Status',
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9)),
                    ),
                    items: ['All', 'Active', 'Dismissed', 'Graduated', 'Withdrawn']
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _statusFilter = v);
                    },
                  ),
                ),
                SizedBox(
                  width: compact ? double.infinity : 200,
                  child: DropdownButtonFormField<String>(
                    value: _classFilter,
                    decoration: InputDecoration(
                      labelText: 'Class',
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9)),
                    ),
                    items: [
                      const DropdownMenuItem(value: 'All', child: Text('All classes')),
                      const DropdownMenuItem(
                          value: 'Unassigned', child: Text('Unassigned')),
                      for (final c in classes)
                        DropdownMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _classFilter = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 45),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_loadError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Center(
                  child: Text(_loadError!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              )
            else if (list.isEmpty)
                _buildEmpty(theme)
              else if (compact)
                  ...list.map((s) => _studentCard(s, theme))
                else
                  _buildTable(list, theme),
            if (students.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${list.length} of ${students.length} students',
                style: TextStyle(
                    fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(ThemeData theme) {
    final filtering =
        _query.isNotEmpty || _statusFilter != 'All' || _classFilter != 'All';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 45),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.school_outlined,
                size: 48,
                color:
                theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
            const SizedBox(height: 13),
            Text(filtering ? 'No matching students' : 'No students yet',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              filtering
                  ? 'Try changing your search or filters.'
                  : widget.readOnly
                  ? 'Students will appear here once they are enrolled.'
                  : 'Add your first student to get started.',
              style: TextStyle(
                  fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
            ),
            if (!filtering && !widget.readOnly) ...[
              const SizedBox(height: 15),
              OutlinedButton.icon(
                onPressed: () => _openForm(),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Add student'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(StudentStatus status) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: status.color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.label.toUpperCase(),
        style: TextStyle(
            color: status.color, fontSize: 9, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _actionsMenu(StudentRecord s) {
    return PopupMenuButton<String>(
      tooltip: 'Actions',
      onSelected: (action) {
        switch (action) {
          case 'view':
            _showDetails(s);
          case 'marks':
            showStudentMarks(
              context,
              organizationId: widget.organizationId,
              studentId: s.id,
              studentName: s.fullName,
              classId: s.classId,
            );
          case 'edit':
            _openForm(existing: s);
          case 'class':
            _changeClass(s);
          case 'dismiss':
            _dismiss(s);
          case 'reinstate':
            _reinstate(s);
          case 'delete':
            _delete(s);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'view', child: Text('View details')),
        const PopupMenuItem(value: 'marks', child: Text('View marks')),
        if (!widget.readOnly) ...[
          const PopupMenuItem(value: 'edit', child: Text('Edit student')),
          const PopupMenuItem(value: 'class', child: Text('Assign class')),
          if (s.status == StudentStatus.active)
            const PopupMenuItem(value: 'dismiss', child: Text('Dismiss student'))
          else
            const PopupMenuItem(value: 'reinstate', child: Text('Reinstate student')),
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'delete',
            child: Text('Delete permanently', style: TextStyle(color: Colors.red)),
          ),
        ],
      ],
    );
  }

  Widget _buildTable(List<StudentRecord> list, ThemeData theme) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columnSpacing: 28,
        headingRowHeight: 45,
        dataRowMinHeight: 62,
        dataRowMaxHeight: 70,
        columns: const [
          DataColumn(label: Text('Student')),
          DataColumn(label: Text('Class')),
          DataColumn(label: Text('Age')),
          DataColumn(label: Text('Parent / guardian')),
          DataColumn(label: Text('Status')),
          DataColumn(label: Text('Actions')),
        ],
        rows: [
          for (final s in list)
            DataRow(
              onSelectChanged: (_) => _showDetails(s),
              cells: [
                DataCell(SizedBox(
                  width: 220,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('No. ${s.admissionNumber}',
                          style: const TextStyle(fontSize: 10, color: Colors.grey)),
                    ],
                  ),
                )),
                DataCell(Text(_classLabel(s))),
                DataCell(Text(_ageOf(s.date('dateOfBirth'))?.toString() ?? '—')),
                DataCell(SizedBox(
                  width: 180,
                  child: s.guardians.isEmpty
                      ? const Text('—')
                      : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.guardians.first.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(s.guardians.first.phone,
                          style: const TextStyle(
                              fontSize: 10, color: Colors.grey)),
                    ],
                  ),
                )),
                DataCell(_statusBadge(s.status)),
                DataCell(_actionsMenu(s)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _studentCard(StudentRecord s, ThemeData theme) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showDetails(s),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(s.fullName,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  _statusBadge(s.status),
                  _actionsMenu(s),
                ],
              ),
              Text('No. ${s.admissionNumber} · ${_classLabel(s)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (s.guardians.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                    '${s.guardians.first.name}'
                        '${s.guardians.first.phone.isEmpty ? '' : ' · ${s.guardians.first.phone}'}',
                    style: const TextStyle(fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 4. DIALOGS
  Widget _detailRow(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(label,
                style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }

  Widget _detailHeading(String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 4),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
  );

  void _showDetails(StudentRecord s) {
    final guardians = s.guardians;
    final dob = s.date('dateOfBirth');
    final age = _ageOf(dob);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Expanded(child: Text(s.fullName)),
            _statusBadge(s.status),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _detailRow('Admission no.', s.admissionNumber),
                _detailRow('Class', _classLabel(s)),
                _detailRow('Residence', s.text('residence')),
                _detailRow('Enrolled', _fmtDate(s.date('enrolmentDate'))),
                _detailRow('Date of birth',
                    '${_fmtDate(dob)}${age == null ? '' : ' ($age years)'}'),
                _detailRow('Gender', s.text('gender')),
                _detailRow('Nationality', s.text('nationality')),
                _detailRow('Home language', s.text('homeLanguage')),
                _detailRow('Previous school', s.text('previousSchool')),
                _detailRow('Address', s.text('address')),
                if (s.status == StudentStatus.dismissed) ...[
                  _detailHeading('Dismissal'),
                  _detailRow('Reason', s.text('dismissalReason')),
                  _detailRow('Notes', s.text('dismissalNotes')),
                  _detailRow('Date', _fmtDate(s.date('dismissedAt'))),
                ],
                _detailHeading('Parents / guardians'),
                if (guardians.isEmpty)
                  const Text('None added yet.',
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
                for (var i = 0; i < guardians.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('${guardians[i].name} (${guardians[i].relationship})'),
                    subtitle: Text([
                      if (guardians[i].phone.isNotEmpty) guardians[i].phone,
                      if (guardians[i].email.isNotEmpty) guardians[i].email,
                    ].join(' · ')),
                    trailing: guardians[i].userId != null
                        ? const Chip(
                        label: Text('Portal access',
                            style: TextStyle(fontSize: 10)))
                        : (!widget.readOnly && guardians[i].email.trim().isNotEmpty)
                        ? TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _giveParentAccess(s, i);
                      },
                      child: const Text('Create login'),
                    )
                        : null,
                  ),
                _detailHeading('Health & emergency'),
                _detailRow('Medical notes', s.text('medicalNotes')),
                _detailRow('Emergency contact',
                    '${s.text('emergencyName')} ${s.text('emergencyPhone')}'.trim()),
                _detailHeading('International details'),
                _detailRow('Passport no.', s.text('passportNumber')),
                _detailRow('Visa expiry', _fmtDate(s.date('visaExpiry'))),
                _detailHeading('Student portal'),
                if (s.userId != null)
                  const Chip(
                      label: Text('Has a student login',
                          style: TextStyle(fontSize: 10)))
                else if (!widget.readOnly && s.text('email').trim().isNotEmpty)
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _giveStudentAccess(s);
                    },
                    child: Text('Create student login (${s.text('email')})'),
                  )
                else
                  const Text('Add an email to the student to create a login.',
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
          ),
        ),
        actions: [
          if (!widget.readOnly)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _openForm(existing: s);
              },
              child: const Text('Edit'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _DismissDialog extends StatefulWidget {
  const _DismissDialog({required this.studentName});

  final String studentName;

  @override
  State<_DismissDialog> createState() => _DismissDialogState();
}

class _DismissDialogState extends State<_DismissDialog> {
  String _reason = _dismissReasons.first;
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Dismiss ${widget.studentName}?'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The student is marked as dismissed. Their records, marks and '
                  'fees history are kept, and you can reinstate them later.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _reason,
              decoration: const InputDecoration(
                labelText: 'Reason',
                border: OutlineInputBorder(),
              ),
              items: _dismissReasons
                  .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                  .toList(),
              onChanged: (v) => setState(() => _reason = v ?? _reason),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(
              context, (reason: _reason, notes: _notes.text.trim())),
          child: const Text('Dismiss student'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 5. FORM  (add / edit student)
// -----------------------------------------------------------------------------
class _GuardianDraft {
  _GuardianDraft({
    String name = '',
    String phone = '',
    String email = '',
    this.relationship = 'Mother',
    this.userId,
  })  : name = TextEditingController(text: name),
        phone = TextEditingController(text: phone),
        email = TextEditingController(text: email);

  final TextEditingController name;
  final TextEditingController phone;
  final TextEditingController email;
  String relationship;
  final String? userId;

  void dispose() {
    name.dispose();
    phone.dispose();
    email.dispose();
  }
}

class _StudentFormPage extends StatefulWidget {
  const _StudentFormPage({
    required this.existing,
    required this.classes,
    required this.onSave,
  });

  final StudentRecord? existing;
  final List<SchoolClass> classes;
  final Future<String?> Function(Map<String, dynamic> data) onSave;

  @override
  State<_StudentFormPage> createState() => _StudentFormPageState();
}

class _StudentFormPageState extends State<_StudentFormPage> {
  // Note: admissionNumber is NOT here - it is generated automatically.
  static const _textKeys = [
    'firstName', 'lastName', 'otherNames', 'nationality',
    'homeLanguage', 'previousSchool', 'address', 'email', 'medicalNotes',
    'emergencyName', 'emergencyPhone', 'passportNumber',
  ];
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> c;
  late List<_GuardianDraft> _guardians;

  DateTime? _dob;
  DateTime? _enrolment;
  DateTime? _visaExpiry;
  String? _gender;
  String _residence = studentResidences.first;
  String? _classId;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    c = {
      for (final k in _textKeys) k: TextEditingController(text: e?.text(k) ?? ''),
    };
    _dob = e?.date('dateOfBirth');
    _enrolment = e?.date('enrolmentDate') ?? (e == null ? DateTime.now() : null);
    _visaExpiry = e?.date('visaExpiry');
    final g = e?.text('gender');
    _gender = studentGenders.contains(g) ? g : null;
    final r = e?.text('residence');
    _residence = studentResidences.contains(r) ? r! : studentResidences.first;
    _classId = widget.classes.any((x) => x.id == e?.classId) ? e?.classId : null;

    final existingGuardians = e?.guardians ?? const <Guardian>[];
    _guardians = existingGuardians.isEmpty
        ? [_GuardianDraft()]
        : [
      for (final x in existingGuardians)
        _GuardianDraft(
          name: x.name,
          phone: x.phone,
          email: x.email,
          relationship: x.relationship,
          userId: x.userId,
        ),
    ];
  }

  @override
  void dispose() {
    for (final k in c.values) {
      k.dispose();
    }
    for (final g in _guardians) {
      g.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_dob == null) {
      setState(() => _error = 'Select the date of birth.');
      return;
    }

    String t(String k) => c[k]!.text.trim();
    final fullName = [t('firstName'), t('otherNames'), t('lastName')]
        .where((s) => s.isNotEmpty)
        .join(' ');
    final className = widget.classes
        .where((x) => x.id == _classId)
        .map((x) => x.name)
        .firstOrNull;

    // The admission number is deliberately absent: it is generated on first
    // save and is never changed afterwards.
    final data = <String, dynamic>{
      'firstName': t('firstName'),
      'lastName': t('lastName'),
      'otherNames': t('otherNames'),
      'fullName': fullName,
      'fullNameLower': fullName.toLowerCase(),
      'gender': _gender,
      'dateOfBirth': Timestamp.fromDate(_dob!),
      'nationality': t('nationality'),
      'homeLanguage': t('homeLanguage'),
      'residence': _residence,
      'enrolmentDate': _enrolment == null ? null : Timestamp.fromDate(_enrolment!),
      'previousSchool': t('previousSchool'),
      'classId': _classId,
      'className': className ?? '',
      'address': t('address'),
      'email': t('email').toLowerCase(),
      'medicalNotes': t('medicalNotes'),
      'emergencyName': t('emergencyName'),
      'emergencyPhone': t('emergencyPhone'),
      'passportNumber': t('passportNumber'),
      'visaExpiry': _visaExpiry == null ? null : Timestamp.fromDate(_visaExpiry!),
      'guardians': [
        for (final g in _guardians)
          if (g.name.text.trim().isNotEmpty)
            Guardian(
              name: g.name.text.trim(),
              relationship: g.relationship,
              phone: g.phone.text.trim(),
              email: g.email.text.trim().toLowerCase(),
              userId: g.userId,
            ).toMap(),
      ],
      'updatedAt': FieldValue.serverTimestamp(),
    };

    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(data);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  // ---------------------------------------------------------------- widgets
  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 12),
    child: Text(title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
  );

  Widget _text(
      String key,
      String label, {
        bool required = false,
        TextInputType? type,
        int maxLines = 1,
        bool email = false,
      }) {
    return TextFormField(
      controller: c[key],
      keyboardType: type,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        border: const OutlineInputBorder(),
      ),
      validator: (v) {
        final value = v?.trim() ?? '';
        if (required && value.isEmpty) return 'Required';
        if (email && value.isNotEmpty && !_emailPattern.hasMatch(value)) {
          return 'Enter a valid email address';
        }
        return null;
      },
    );
  }

  /// Read-only box showing the admission number (or a note that it will be
  /// generated automatically when the student is saved).
  Widget _admissionField() {
    final number = widget.existing?.admissionNumber ?? '';
    final generated = number.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Admission number',
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        suffixIcon: const Icon(Icons.auto_awesome_outlined, size: 18),
      ),
      child: Text(
        generated ? number : 'Generated automatically on save',
        style: TextStyle(
          fontWeight: generated ? FontWeight.w700 : FontWeight.normal,
          color: generated ? null : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _pair(Widget a, Widget b) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 560) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: a),
            const SizedBox(width: 14),
            Expanded(child: b),
          ],
        );
      }
      return Column(children: [a, const SizedBox(height: 14), b]);
    });
  }

  Widget _gap() => const SizedBox(height: 14);

  Widget _dateField(
      String label,
      DateTime? value,
      ValueChanged<DateTime?> onChanged, {
        required DateTime first,
        required DateTime last,
        required DateTime initial,
        bool required = false,
      }) {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? initial,
          firstDate: first,
          lastDate: last,
        );
        if (picked != null) setState(() => onChanged(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(value == null ? 'Select date' : _fmtDate(value)),
      ),
    );
  }

  Widget _guardianCard(int index) {
    final g = _guardians[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Text('Parent / guardian ${index + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                if (g.userId != null)
                  const Chip(
                      label:
                      Text('Portal access', style: TextStyle(fontSize: 10))),
                if (_guardians.length > 1)
                  IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.close, size: 19),
                    onPressed: () => setState(() {
                      _guardians.removeAt(index).dispose();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _pair(
              TextFormField(
                controller: g.name,
                decoration: const InputDecoration(
                    labelText: 'Full name', border: OutlineInputBorder()),
              ),
              DropdownButtonFormField<String>(
                value: guardianRelationships.contains(g.relationship)
                    ? g.relationship
                    : 'Guardian',
                decoration: const InputDecoration(
                    labelText: 'Relationship', border: OutlineInputBorder()),
                items: guardianRelationships
                    .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (v) => setState(() => g.relationship = v ?? 'Guardian'),
              ),
            ),
            _gap(),
            _pair(
              TextFormField(
                controller: g.phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'Phone', border: OutlineInputBorder()),
              ),
              TextFormField(
                controller: g.email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'Email (needed for a portal login)',
                    border: OutlineInputBorder()),
                validator: (v) {
                  final value = v?.trim() ?? '';
                  if (value.isNotEmpty && !_emailPattern.hasMatch(value)) {
                    return 'Enter a valid email address';
                  }
                  return null;
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit student' : 'Add student'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _submit,
              icon: _saving
                  ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check, size: 18),
              label: Text(editing ? 'Save changes' : 'Save student'),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_error!,
                          style: TextStyle(color: scheme.onErrorContainer)),
                    ),

                  _section('Basic information'),
                  _pair(_text('firstName', 'First name', required: true),
                      _text('lastName', 'Last name', required: true)),
                  _gap(),
                  _pair(
                    _text('otherNames', 'Other names'),
                    _admissionField(),
                  ),
                  _gap(),
                  _pair(
                    _dateField('Date of birth', _dob, (d) => _dob = d,
                        first: DateTime(1990),
                        last: now,
                        initial: DateTime(now.year - 10),
                        required: true),
                    DropdownButtonFormField<String>(
                      value: _gender,
                      decoration: const InputDecoration(
                          labelText: 'Gender *', border: OutlineInputBorder()),
                      items: studentGenders
                          .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                          .toList(),
                      onChanged: (v) => setState(() => _gender = v),
                      validator: (v) => v == null ? 'Required' : null,
                    ),
                  ),
                  _gap(),
                  _pair(_text('nationality', 'Nationality'),
                      _text('homeLanguage', 'Home language')),

                  _section('School'),
                  _pair(
                    DropdownButtonFormField<String?>(
                      value: _classId,
                      decoration: const InputDecoration(
                          labelText: 'Class', border: OutlineInputBorder()),
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('Unassigned')),
                        for (final x in widget.classes)
                          DropdownMenuItem<String?>(
                              value: x.id, child: Text(x.name)),
                      ],
                      onChanged: (v) => setState(() => _classId = v),
                    ),
                    DropdownButtonFormField<String>(
                      value: _residence,
                      decoration: const InputDecoration(
                          labelText: 'Residence', border: OutlineInputBorder()),
                      items: studentResidences
                          .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => _residence = v ?? _residence),
                    ),
                  ),
                  if (widget.classes.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'No classes yet. Create them on the Classes & Homerooms page.',
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ),
                  _gap(),
                  _pair(
                    _dateField('Enrolment date', _enrolment, (d) => _enrolment = d,
                        first: DateTime(2000),
                        last: DateTime(now.year + 2),
                        initial: now),
                    _text('previousSchool', 'Previous school'),
                  ),

                  _section('Contact'),
                  _text('address', 'Home address', maxLines: 2),
                  _gap(),
                  _text('email', 'Student email (optional, for a Student Portal login)',
                      type: TextInputType.emailAddress, email: true),

                  _section('Parents / guardians'),
                  for (var i = 0; i < _guardians.length; i++) _guardianCard(i),
                  OutlinedButton.icon(
                    onPressed: () =>
                        setState(() => _guardians.add(_GuardianDraft(relationship: 'Father'))),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add another parent / guardian'),
                  ),

                  _section('Health & emergency'),
                  _text('medicalNotes', 'Medical notes / allergies', maxLines: 3),
                  _gap(),
                  _pair(_text('emergencyName', 'Emergency contact name'),
                      _text('emergencyPhone', 'Emergency contact phone',
                          type: TextInputType.phone)),

                  _section('International details (optional)'),
                  _pair(
                    _text('passportNumber', 'Passport number'),
                    _dateField('Visa expiry', _visaExpiry, (d) => _visaExpiry = d,
                        first: DateTime(2000),
                        last: DateTime(2100),
                        initial: now),
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}