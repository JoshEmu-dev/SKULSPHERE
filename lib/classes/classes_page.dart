// Save as: lib/classes/classes_page.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../curriculum/grading.dart' show mapsOf;

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;
typedef _Write = (DocumentReference<Map<String, dynamic>>, Map<String, dynamic>);

/// A year level defined on the Curriculum page, in curriculum order.
class _Level {
  const _Level(this.id, this.name, this.stageId, this.stageName);
  final String id, name, stageId, stageName;
  String get label => '$stageName · $name';
}

String _s(Map<String, dynamic> data, String key) => '${data[key] ?? ''}';

InputDecoration _decoration(String label, [String? helper]) => InputDecoration(
  labelText: label,
  helperText: helper,
  helperMaxLines: 2,
  isDense: true,
  border: const OutlineInputBorder(),
);

Widget _dropdown(String label, String? value, Map<String?, String> options,
    ValueChanged<String?> onChanged) =>
    DropdownButtonFormField<String?>(
      value: options.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: _decoration(label),
      items: [
        for (final e in options.entries)
          DropdownMenuItem<String?>(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: onChanged,
    );

class ClassesPage extends StatefulWidget {
  const ClassesPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<ClassesPage> createState() => _ClassesPageState();
}

class _ClassesPageState extends State<ClassesPage> {
  late final DocumentReference<Map<String, dynamic>> _org = FirebaseFirestore
      .instance
      .collection('organizations')
      .doc(widget.organizationId);

  final _subs = <StreamSubscription<Object?>>[];
  List<_Doc>? _classes, _students, _staff;
  List<_Level>? _levels;
  String? _loadError;
  bool _busy = false;

  String? _stageFilter, _levelFilter, _streamFilter;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    void failed(Object e) {
      if (mounted) setState(() => _loadError = '$e');
    }

    void watch(String name, void Function(List<_Doc>) save) {
      _subs.add(_org.collection(name).snapshots().listen((snap) {
        if (mounted) setState(() => save(snap.docs));
      }, onError: failed));
    }

    watch('classes', (docs) => _classes = docs);
    watch('students', (docs) => _students = docs);
    watch('staff', (docs) => _staff = docs);
    _subs.add(_org
        .collection('academic')
        .doc('curriculum')
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      setState(() => _levels = [
        for (final stage in mapsOf(snap.data()?['stages']))
          for (final level in mapsOf(stage['levels']))
            _Level('${level['id']}', '${level['name']}', '${stage['id']}',
                '${stage['name']}'),
      ]);
    }, onError: failed));
  }

  void _cancel() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  // ------------------------------------------------------------- helpers
  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  _Level? _levelOf(_Doc c) {
    for (final l in _levels!) {
      if (l.id == c.data()['levelId']) return l;
    }
    return null;
  }

  /// Active students in a class. Only these count towards capacity.
  List<_Doc> _membersOf(String classId) => _students!
      .where((s) =>
  s.data()['classId'] == classId && _isActive(s))
      .toList()
    ..sort((a, b) =>
        _s(a.data(), 'fullName').compareTo(_s(b.data(), 'fullName')));

  bool _isActive(_Doc s) => (s.data()['status'] ?? 'active') == 'active';

  bool _hasClass(_Doc s) =>
      _classes!.any((c) => c.id == s.data()['classId']);

  List<_Doc> get _unassigned =>
      _students!.where((s) => _isActive(s) && !_hasClass(s)).toList();

  /// Free places, or null when the class has no capacity limit.
  int? _spaceIn(_Doc c) {
    final capacity = (c.data()['capacity'] as num?)?.toInt();
    return capacity == null ? null : capacity - _membersOf(c.id).length;
  }

  /// Level order from the curriculum, then name.
  List<_Doc> get _sorted {
    int order(_Doc c) {
      final i = _levels!.indexWhere((l) => l.id == c.data()['levelId']);
      return i < 0 ? _levels!.length : i;
    }

    return [..._classes!]..sort((a, b) {
      final byLevel = order(a).compareTo(order(b));
      return byLevel != 0
          ? byLevel
          : _s(a.data(), 'name').compareTo(_s(b.data(), 'name'));
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _toast('Something went wrong. Some changes may not be saved: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves many updates. Firestore limits the size of one batch.
  Future<void> _commit(List<_Write> writes) async {
    for (var i = 0; i < writes.length; i += 400) {
      final batch = FirebaseFirestore.instance.batch();
      for (final (ref, data) in writes.skip(i).take(400)) {
        batch.update(ref, {...data, 'updatedAt': FieldValue.serverTimestamp()});
      }
      await batch.commit();
    }
  }

  /// Applications still in progress that point to this class.
  Future<List<_Doc>> _openApplications(String classId) async {
    final snap = await _org
        .collection('admissions')
        .where('classId', isEqualTo: classId)
        .get();
    return snap.docs
        .where((d) => !['enrolled', 'rejected'].contains(d.data()['status']))
        .toList();
  }

  // ------------------------------------------------------------- actions
  Future<void> _addClasses() async {
    final input = await showDialog<_NewClasses>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddClassesDialog(levels: _levels!),
    );
    if (input == null) return;
    await _run(() async {
      final taken = {
        for (final c in _classes!) _s(c.data(), 'name').toLowerCase(),
      };
      final batch = FirebaseFirestore.instance.batch();
      var added = 0;
      for (final stream in input.streams.isEmpty ? [''] : input.streams) {
        final name = '${input.level.name} $stream'.trim();
        if (!taken.add(name.toLowerCase())) continue;
        batch.set(_org.collection('classes').doc(), {
          'name': name,
          'levelId': input.level.id,
          'levelName': input.level.name,
          'stream': stream,
          'capacity': input.capacity,
          'homeroomStaffId': null,
          'homeroomName': '',
          'createdAt': FieldValue.serverTimestamp(),
        });
        added++;
      }
      if (added > 0) await batch.commit();
      _toast(added == 0 ? 'Those classes already exist.' : '$added added.');
    });
  }

  Future<void> _editClass(_Doc c) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditClassDialog(
        data: c.data(),
        levels: _levels!,
        staff: _staff!,
        enrolled: _membersOf(c.id).length,
      ),
    );
    if (values == null) return;
    await _run(() async {
      final name = values['name'] as String;
      if (_classes!.any((o) =>
      o.id != c.id &&
          _s(o.data(), 'name').toLowerCase() == name.toLowerCase())) {
        _toast('A class called $name already exists.');
        return;
      }
      final writes = <_Write>[(c.reference, values)];
      // A renamed class is renamed on student and application records too.
      if (name != c.data()['name']) {
        for (final s in _students!) {
          if (s.data()['classId'] == c.id) {
            writes.add((s.reference, {'className': name}));
          }
        }
        for (final a in await _openApplications(c.id)) {
          writes.add((a.reference, {'className': name}));
        }
      }
      await _commit(writes);
      _toast('Class updated.');
    });
  }

  Future<void> _deleteClass(_Doc c) async {
    if (_students!.any((s) => s.data()['classId'] == c.id)) {
      _toast('Student records still use this class, including any who have '
          'left. Move them first on the Students page.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${c.data()['name']}?'),
        content: const Text('Applications for this class will show no class.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await _commit([
        for (final a in await _openApplications(c.id))
          (a.reference, {'classId': null, 'className': ''}),
      ]);
      await c.reference.delete();
      _toast('Class deleted.');
    });
  }

  Future<void> _remove(_Doc student) => _run(() async {
    await _commit([
      (student.reference, {'classId': null, 'className': ''}),
    ]);
    _toast('Removed from class.');
  });

  /// [target] preselects a class.
  Future<void> _assign([_Doc? target]) async {
    final choice = await showDialog<_Assignment>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AssignDialog(
        students: _students!.where(_isActive).toList(),
        classes: _sorted,
        levels: _levels!,
        hasClass: _hasClass,
        targetId: target?.id,
      ),
    );
    if (choice == null) return;

    await _run(() async {
      // Use the latest lists, which may have changed while the dialog was open.
      final chosen = _students!
          .where((s) => choice.studentIds.contains(s.id) && _isActive(s))
          .toList()
        ..sort((a, b) =>
            _s(a.data(), 'fullName').compareTo(_s(b.data(), 'fullName')));
      final targets = _sorted
          .where((c) => choice.classId != null
          ? c.id == choice.classId
          : c.data()['levelId'] == choice.levelId)
          .toList();
      if (chosen.isEmpty || targets.isEmpty) {
        _toast('The students or class changed. Nothing was assigned.');
        return;
      }

      final moving = {for (final s in chosen) s.id};
      // Head count in each target, not counting the students being placed.
      final counts = {
        for (final c in targets)
          c.id: _membersOf(c.id).where((s) => !moving.contains(s.id)).length,
      };

      final writes = <_Write>[];
      for (final student in chosen) {
        // Pick the class with the fewest students that still has space.
        _Doc? best;
        for (final c in targets) {
          final capacity = (c.data()['capacity'] as num?)?.toInt();
          if (capacity != null && counts[c.id]! >= capacity) continue;
          if (best == null || counts[c.id]! < counts[best.id]!) best = c;
        }
        if (best == null) {
          _toast('Not enough space for ${chosen.length} students. '
              'Nothing was changed. Choose fewer or raise a capacity.');
          return;
        }
        counts[best.id] = counts[best.id]! + 1;
        writes.add((
        student.reference,
        {'classId': best.id, 'className': best.data()['name']},
        ));
      }
      await _commit(writes);
      _toast('${writes.length} student(s) assigned.');
    });
  }

  void _showMembers(_Doc c) {
    final members = _membersOf(c.id);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${c.data()['name']} · ${members.length} student(s)'),
        content: SizedBox(
          width: 460,
          height: 420,
          child: members.isEmpty
              ? const Center(child: Text('No students in this class yet.'))
              : ListView(children: [
            for (final s in members)
              ListTile(
                dense: true,
                title: Text(_s(s.data(), 'fullName')),
                subtitle: Text(_s(s.data(), 'admissionNumber')),
                trailing: IconButton(
                  tooltip: 'Remove from class',
                  icon: const Icon(Icons.person_remove_outlined),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _remove(s);
                  },
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close')),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Could not load classes: $_loadError',
              textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              _cancel();
              setState(() => _loadError = null);
              _listen();
            },
            child: const Text('Retry'),
          ),
        ]),
      );
    }
    if (_classes == null ||
        _students == null ||
        _staff == null ||
        _levels == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final theme = Theme.of(context);
    final levels = _levels!;
    final stages = <String?, String>{
      null: 'All stages',
      for (final l in levels) l.stageId: l.stageName,
    };
    final levelOptions = <String?, String>{
      null: 'All year levels',
      for (final l in levels)
        if (_stageFilter == null || l.stageId == _stageFilter) l.id: l.label,
    };
    final streamNames = {
      for (final c in _classes!)
        if (_s(c.data(), 'stream').isNotEmpty) _s(c.data(), 'stream'),
    }.toList()
      ..sort();
    final streams = <String?, String>{
      null: 'All streams',
      for (final s in streamNames) s: s,
    };

    // A filter whose option has disappeared is treated as "All".
    final stage = stages.containsKey(_stageFilter) ? _stageFilter : null;
    final level = levelOptions.containsKey(_levelFilter) ? _levelFilter : null;
    final stream = streams.containsKey(_streamFilter) ? _streamFilter : null;
    final query = _search.trim().toLowerCase();

    final shown = _sorted.where((c) {
      final d = c.data();
      return (stage == null || _levelOf(c)?.stageId == stage) &&
          (level == null || d['levelId'] == level) &&
          (stream == null || d['stream'] == stream) &&
          '${_s(d, 'name')} ${_s(d, 'homeroomName')}'
              .toLowerCase()
              .contains(query);
    }).toList();
    final unassigned = _unassigned.length;

    Widget box(Widget child) => SizedBox(width: 220, child: child);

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
            Text('Classes & Homerooms',
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800)),
            Wrap(spacing: 10, runSpacing: 10, children: [
              OutlinedButton.icon(
                onPressed:
                _busy || _classes!.isEmpty ? null : () => _assign(),
                icon: const Icon(Icons.group_add_outlined, size: 18),
                label: const Text('Assign students'),
              ),
              FilledButton.icon(
                onPressed: _busy || levels.isEmpty ? null : _addClasses,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add classes'),
              ),
            ]),
          ],
        ),
        const SizedBox(height: 8),
        Text('${_classes!.length} classes · '
            '$unassigned active student(s) without a class'),
        if (levels.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('First add stages and year levels on the Curriculum '
                'page.'),
          ),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 12, children: [
          box(_dropdown(
              'Stage',
              stage,
              stages,
                  (v) => setState(() {
                _stageFilter = v;
                _levelFilter = null;
              }))),
          box(_dropdown('Year level', level, levelOptions,
                  (v) => setState(() => _levelFilter = v))),
          box(_dropdown('Stream', stream, streams,
                  (v) => setState(() => _streamFilter = v))),
          box(TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: _decoration('Search class or tutor'),
          )),
        ]),
        const SizedBox(height: 16),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(_classes!.isEmpty
                  ? 'No classes yet.'
                  : 'No classes match your filters.'),
            ),
          ),
        for (final c in shown) _card(theme, c),
      ],
    );
  }

  Widget _card(ThemeData theme, _Doc c) {
    final d = c.data();
    final count = _membersOf(c.id).length;
    final capacity = (d['capacity'] as num?)?.toInt();
    final space = _spaceIn(c);
    final tutor = _s(d, 'homeroomName');
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: space != null && space < 0
                ? theme.colorScheme.error
                : theme.colorScheme.outlineVariant),
      ),
      child: ListTile(
        onTap: () => _showMembers(c),
        title: Text(_s(d, 'name'),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
            '${_levelOf(c)?.label ?? 'No year level: edit this class'}\n'
                '${capacity == null ? '$count students' : '$count of $capacity students'}'
                '${space != null && space < 0 ? ' (over capacity)' : ''}'
                ' · Homeroom: ${tutor.isEmpty ? 'not assigned' : tutor}'),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          enabled: !_busy,
          onSelected: (action) {
            switch (action) {
              case 'view':
                _showMembers(c);
              case 'assign':
                _assign(c);
              case 'edit':
                _editClass(c);
              case 'delete':
                _deleteClass(c);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'view', child: Text('View students')),
            PopupMenuItem(value: 'assign', child: Text('Assign students')),
            PopupMenuItem(value: 'edit', child: Text('Edit class / tutor')),
            PopupMenuItem(value: 'delete', child: Text('Delete class')),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- dialogs
class _NewClasses {
  const _NewClasses(this.level, this.streams, this.capacity);
  final _Level level;
  final List<String> streams;
  final int? capacity;
}

/// Returns an error for a capacity that is not blank or a positive number.
String? _checkCapacity(String text) {
  if (text.trim().isEmpty) return null;
  final n = int.tryParse(text.trim());
  return n == null || n < 1 ? 'Enter a whole number above 0' : null;
}

class _AddClassesDialog extends StatefulWidget {
  const _AddClassesDialog({required this.levels});
  final List<_Level> levels;

  @override
  State<_AddClassesDialog> createState() => _AddClassesDialogState();
}

class _AddClassesDialogState extends State<_AddClassesDialog> {
  final _streams = TextEditingController();
  final _capacity = TextEditingController();
  String? _levelId;
  String? _error;

  @override
  void dispose() {
    _streams.dispose();
    _capacity.dispose();
    super.dispose();
  }

  List<String> get _streamList {
    final seen = <String>{};
    return [
      for (final s in _streams.text.split(RegExp(r'[,\n]')))
        if (s.trim().isNotEmpty && seen.add(s.trim().toLowerCase())) s.trim(),
    ];
  }

  _Level? get _level {
    for (final l in widget.levels) {
      if (l.id == _levelId) return l;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final level = _level;
    final names = level == null
        ? ''
        : (_streamList.isEmpty
        ? level.name
        : _streamList.map((s) => '${level.name} $s').join(', '));
    return AlertDialog(
      title: const Text('Add classes'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _dropdown(
                'Year level',
                _levelId,
                {for (final l in widget.levels) l.id: l.label},
                    (v) => setState(() => _levelId = v)),
            const SizedBox(height: 12),
            TextField(
              controller: _streams,
              onChanged: (_) => setState(() {}),
              decoration: _decoration('Streams (e.g. Blue, East)',
                  'Separate with commas. Leave blank if there are no streams.'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration:
              _decoration('Capacity of each class (blank = no limit)'),
            ),
            if (names.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Will create: $names'),
            ],
            if (_error != null)
              Text(_error!,
                  style:
                  TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final error = level == null
                ? 'Choose a year level.'
                : _checkCapacity(_capacity.text);
            if (error != null) {
              setState(() => _error = error);
              return;
            }
            Navigator.pop(
                context,
                _NewClasses(level!, _streamList,
                    int.tryParse(_capacity.text.trim())));
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _EditClassDialog extends StatefulWidget {
  const _EditClassDialog({
    required this.data,
    required this.levels,
    required this.staff,
    required this.enrolled,
  });
  final Map<String, dynamic> data;
  final List<_Level> levels;
  final List<_Doc> staff;
  final int enrolled;

  @override
  State<_EditClassDialog> createState() => _EditClassDialogState();
}

class _EditClassDialogState extends State<_EditClassDialog> {
  late final _stream = TextEditingController(text: _s(widget.data, 'stream'));
  late final _capacity =
  TextEditingController(text: _s(widget.data, 'capacity'));
  late String? _levelId = widget.data['levelId'] as String?;
  late String? _tutorId = widget.data['homeroomStaffId'] as String?;
  String? _error;

  @override
  void dispose() {
    _stream.dispose();
    _capacity.dispose();
    super.dispose();
  }

  void _save() {
    _Level? level;
    for (final l in widget.levels) {
      if (l.id == _levelId) level = l;
    }
    var error =
    level == null ? 'Choose a year level.' : _checkCapacity(_capacity.text);
    final capacity = int.tryParse(_capacity.text.trim());
    if (error == null && capacity != null && capacity < widget.enrolled) {
      error = 'This class already has ${widget.enrolled} students.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    var tutorName = '';
    String? tutorId;
    Object? tutorUid; // lets the class teacher open this class's mark sheet
    for (final s in widget.staff) {
      if (s.id == _tutorId) {
        tutorId = s.id;
        tutorUid = s.data()['userId'];
        tutorName = _s(s.data(), 'fullName');
      }
    }
    final stream = _stream.text.trim();
    Navigator.pop<Map<String, dynamic>>(context, {
      'name': '${level!.name} $stream'.trim(),
      'levelId': level.id,
      'levelName': level.name,
      'stream': stream,
      'capacity': capacity,
      'homeroomStaffId': tutorId,
      'homeroomName': tutorName,
      'homeroomUid': tutorUid,
    });
  }

  @override
  Widget build(BuildContext context) {
    final tutors = widget.staff.where((s) =>
        ['teacher', 'classTeacher'].contains(s.data()['role']));
    return AlertDialog(
      title: Text('Edit ${widget.data['name']}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _dropdown(
                'Year level',
                _levelId,
                {for (final l in widget.levels) l.id: l.label},
                    (v) => setState(() => _levelId = v)),
            const SizedBox(height: 12),
            TextField(
              controller: _stream,
              decoration: _decoration('Stream (optional)',
                  'The class name becomes year level + stream.'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: _decoration('Capacity (blank = no limit)'),
            ),
            const SizedBox(height: 12),
            _dropdown(
                'Homeroom tutor',
                _tutorId,
                {
                  null: 'Not assigned',
                  for (final s in tutors) s.id: _s(s.data(), 'fullName'),
                },
                    (v) => setState(() => _tutorId = v)),
            if (_error != null)
              Text(_error!,
                  style:
                  TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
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

class _Assignment {
  const _Assignment(this.studentIds, this.classId, this.levelId);
  final Set<String> studentIds;
  final String? classId; // one class, or
  final String? levelId; // share between all classes of a level
}

class _AssignDialog extends StatefulWidget {
  const _AssignDialog({
    required this.students,
    required this.classes,
    required this.levels,
    required this.hasClass,
    required this.targetId,
  });
  final List<_Doc> students, classes;
  final List<_Level> levels;
  final bool Function(_Doc) hasClass;
  final String? targetId;

  @override
  State<_AssignDialog> createState() => _AssignDialogState();
}

class _AssignDialogState extends State<_AssignDialog> {
  final _selected = <String>{};
  late String? _target =
  widget.targetId == null ? null : 'class:${widget.targetId}';
  bool _onlyUnassigned = true;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final targets = <String?, String>{
      for (final c in widget.classes)
        'class:${c.id}': _s(c.data(), 'name'),
      for (final l in widget.levels)
        if (widget.classes.where((c) => c.data()['levelId'] == l.id).length >
            1)
          'level:${l.id}': 'Share evenly: all ${l.name} streams',
    };
    final targetId =
    _target?.startsWith('class:') == true ? _target!.substring(6) : null;
    final query = _search.trim().toLowerCase();
    final list = widget.students.where((s) {
      if (targetId != null && s.data()['classId'] == targetId) return false;
      if (_onlyUnassigned && widget.hasClass(s)) return false;
      return '${_s(s.data(), 'fullName')} ${_s(s.data(), 'admissionNumber')}'
          .toLowerCase()
          .contains(query);
    }).toList()
      ..sort((a, b) =>
          _s(a.data(), 'fullName').compareTo(_s(b.data(), 'fullName')));

    return AlertDialog(
      title: const Text('Assign students'),
      content: SizedBox(
        width: 500,
        height: 500,
        child: Column(children: [
          const SizedBox(height: 8),
          _dropdown('Assign to', _target, targets,
                  (v) => setState(() => _target = v)),
          const SizedBox(height: 10),
          TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: _decoration('Search name or admission number'),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Only students without a class'),
            value: _onlyUnassigned,
            // Clear ticks so that hidden students are never moved.
            onChanged: (v) => setState(() {
              _onlyUnassigned = v;
              _selected.clear();
            }),
          ),
          Row(children: [
            Expanded(child: Text('${_selected.length} selected')),
            TextButton(
              onPressed: () =>
                  setState(() => _selected.addAll(list.map((s) => s.id))),
              child: const Text('Select all shown'),
            ),
            TextButton(
              onPressed: () => setState(_selected.clear),
              child: const Text('Clear'),
            ),
          ]),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('No students to show.'))
                : ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final s = list[i];
                final current = widget.hasClass(s)
                    ? _s(s.data(), 'className')
                    : 'No class';
                return CheckboxListTile(
                  dense: true,
                  value: _selected.contains(s.id),
                  title: Text(_s(s.data(), 'fullName')),
                  subtitle: Text(
                      '${_s(s.data(), 'admissionNumber')} · $current'),
                  onChanged: (on) => setState(() => on == true
                      ? _selected.add(s.id)
                      : _selected.remove(s.id)),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: !targets.containsKey(_target) || _selected.isEmpty
              ? null
              : () {
            final isClass = _target!.startsWith('class:');
            final id = _target!.substring(6);
            Navigator.pop(
                context,
                _Assignment({..._selected}, isClass ? id : null,
                    isClass ? null : id));
          },
          child: const Text('Assign'),
        ),
      ],
    );
  }
}