// Save as: lib/curriculum/curriculum_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'grading.dart';

/// Suggested stages for the curriculum set by the platform owner.
/// Starting points only: the school edits them.
Map<String, List<String>> _suggestedStages(String curriculum, String country) {
  List<String> range(String prefix, int from, int to) =>
      [for (var i = from; i <= to; i++) '$prefix$i'];

  switch (curriculum) {
    case 'Cambridge':
      return {
        'Primary': range('Stage ', 1, 6),
        'Lower Secondary': range('Stage ', 7, 9),
        'Upper Secondary (IGCSE)': range('Year ', 10, 11),
        'AS & A Level': range('Year ', 12, 13),
      };
    case 'International Baccalaureate (IB)':
      return {
        'Primary Years (PYP)': range('Grade ', 1, 5),
        'Middle Years (MYP)': range('MYP ', 1, 5),
        'Diploma (DP)': range('DP', 1, 2),
      };
    case 'British':
      return {
        'Key Stage 1': range('Year ', 1, 2),
        'Key Stage 2': range('Year ', 3, 6),
        'Key Stage 3': range('Year ', 7, 9),
        'Key Stage 4': range('Year ', 10, 11),
        'Key Stage 5': range('Year ', 12, 13),
      };
    case 'American':
      return {
        'Elementary School': range('Grade ', 1, 5),
        'Middle School': range('Grade ', 6, 8),
        'High School': range('Grade ', 9, 12),
      };
    case 'National / Custom':
      if (country == 'Uganda') {
        return {
          'Primary': range('P', 1, 7),
          'O-Level': range('S', 1, 4),
          'A-Level': range('S', 5, 6),
        };
      }
      return {};
    default:
      return {};
  }
}

String _newId() => FirebaseFirestore.instance.collection('ids').doc().id;

/// One entry per line, without blanks or repeats (ignoring capitals).
List<String> _lines(String text) {
  final seen = <String>{};
  return [
    for (final line in text.split('\n').map((s) => s.trim()))
      if (line.isNotEmpty && seen.add(line.toLowerCase())) line,
  ];
}

InputDecoration _decoration(String label, [String? helper]) => InputDecoration(
  labelText: label,
  helperText: helper,
  helperMaxLines: 2,
  alignLabelWithHint: true,
  border: const OutlineInputBorder(),
);

class CurriculumPage extends StatefulWidget {
  const CurriculumPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<CurriculumPage> createState() => _CurriculumPageState();
}

class _CurriculumPageState extends State<CurriculumPage> {
  late final DocumentReference<Map<String, dynamic>> _org = FirebaseFirestore
      .instance
      .collection('organizations')
      .doc(widget.organizationId);
  late final DocumentReference<Map<String, dynamic>> _planRef =
  _org.collection('academic').doc('curriculum');
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _orgStream =
  _org.snapshots();
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _planStream =
  _planRef.snapshots();

  bool _busy = false;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Applies a change to the LATEST saved plan, so one admin does not
  /// silently overwrite another. [change] returns an error message or null.
  Future<void> _change(String? Function(Map<String, dynamic> plan) change,
      [String success = 'Saved.']) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final error =
      await FirebaseFirestore.instance.runTransaction<String?>((tx) async {
        final snap = await tx.get(_planRef);
        final plan = Map<String, dynamic>.from(snap.data() ?? {});
        final error = change(plan);
        if (error == null) {
          plan['updatedAt'] = FieldValue.serverTimestamp();
          tx.set(_planRef, plan);
        }
        return error;
      });
      _toast(error ?? success);
    } catch (e) {
      _toast('Could not save: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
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
    return ok == true;
  }

  /// True if any class is linked to one of these year levels.
  Future<bool> _levelsInUse(Set<String> levelIds) async {
    if (levelIds.isEmpty) return false;
    final classes = await _org.collection('classes').get();
    return classes.docs.any((d) => levelIds.contains(d.data()['levelId']));
  }

  // ------------------------------------------------------------- stages
  Future<void> _addSuggested(Map<String, List<String>> suggestions) async {
    final ok = await _confirm(
      'Add suggested stages?',
      '${suggestions.keys.join('\n')}\n\n'
          'Check them afterwards. Edit or delete any your school does not offer.',
    );
    if (!ok) return;
    await _change((plan) {
      final stages = mapsOf(plan['stages']);
      final names = {for (final s in stages) '${s['name']}'.toLowerCase()};
      for (final e in suggestions.entries) {
        if (names.contains(e.key.toLowerCase())) continue;
        stages.add({
          'id': _newId(),
          'name': e.key,
          'scaleId': null,
          'levels': [
            for (final l in e.value) {'id': _newId(), 'name': l},
          ],
          'subjects': <Map<String, dynamic>>[],
        });
      }
      plan['stages'] = stages;
      return null;
    }, 'Suggested stages added.');
  }

  Future<void> _editStage(List<Map<String, dynamic>> scales,
      [Map<String, dynamic>? stage]) async {
    final result = await showDialog<_StageInput>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StageDialog(stage: stage, scales: scales),
    );
    if (result == null) return;

    final id = stage == null ? _newId() : stage['id'] as String;
    final oldLevels = mapsOf(stage?['levels']);

    // Keep a level's ID if its name is unchanged, or if it was renamed in
    // place, so classes stay linked.
    final newNames = {for (final n in result.levels) n.toLowerCase()};
    final used = <String>{};
    final levels = <Map<String, dynamic>>[];
    for (var i = 0; i < result.levels.length; i++) {
      final name = result.levels[i];
      String? levelId;
      for (final old in oldLevels) {
        if ('${old['name']}'.toLowerCase() == name.toLowerCase()) {
          levelId = old['id'] as String;
        }
      }
      if (levelId == null &&
          oldLevels.length == result.levels.length &&
          !newNames.contains('${oldLevels[i]['name']}'.toLowerCase())) {
        levelId = oldLevels[i]['id'] as String;
      }
      levelId ??= _newId();
      used.add(levelId);
      levels.add({'id': levelId, 'name': name});
    }
    final removed = {
      for (final old in oldLevels)
        if (!used.contains(old['id'])) old['id'] as String,
    };

    try {
      if (await _levelsInUse(removed)) {
        _toast('A year level you removed still has classes. '
            'Move those classes first.');
        return;
      }
    } catch (e) {
      _toast('Could not check classes: $e');
      return;
    }

    await _change((plan) {
      final stages = mapsOf(plan['stages']);
      if (stages.any((s) =>
      s['id'] != id &&
          '${s['name']}'.toLowerCase() == result.name.toLowerCase())) {
        return 'A stage with that name already exists.';
      }
      final index = stages.indexWhere((s) => s['id'] == id);
      if (stage != null && index < 0) return 'That stage no longer exists.';

      final subjects =
      index < 0 ? <Map<String, dynamic>>[] : mapsOf(stages[index]['subjects']);
      for (final subject in subjects) {
        final limited = stringsOf(subject['levelIds']);
        if (limited.isEmpty) continue; // taught at all levels
        final kept = limited.where((l) => !removed.contains(l)).toList();
        if (kept.isEmpty) {
          return '${subject['name']} is only taught at a level you removed. '
              'Edit that subject first.';
        }
        subject['levelIds'] = kept;
      }
      final updated = {
        'id': id,
        'name': result.name,
        'scaleId': result.scaleId,
        'levels': levels,
        'subjects': subjects,
      };
      if (index < 0) {
        stages.add(updated);
      } else {
        stages[index] = updated;
      }
      plan['stages'] = stages;
      return null;
    });
  }

  Future<void> _deleteStage(Map<String, dynamic> stage) async {
    if (!await _confirm('Delete ${stage['name']}?',
        'Its year levels and subjects will also be deleted.')) {
      return;
    }
    try {
      final ids = {for (final l in mapsOf(stage['levels'])) l['id'] as String};
      if (await _levelsInUse(ids)) {
        _toast('This stage still has classes. Move them first.');
        return;
      }
    } catch (e) {
      _toast('Could not check classes: $e');
      return;
    }
    await _change((plan) {
      plan['stages'] = mapsOf(plan['stages'])
        ..removeWhere((s) => s['id'] == stage['id']);
      return null;
    }, 'Stage deleted.');
  }

  // ----------------------------------------------------------- subjects
  /// Changes the subject list of one stage.
  Future<void> _changeSubjects(
      String stageId,
      String? Function(List<Map<String, dynamic>> subjects) change,
      ) =>
      _change((plan) {
        final stages = mapsOf(plan['stages']);
        final index = stages.indexWhere((s) => s['id'] == stageId);
        if (index < 0) return 'That stage no longer exists.';
        final subjects = mapsOf(stages[index]['subjects']);
        final error = change(subjects);
        stages[index]['subjects'] = subjects;
        plan['stages'] = stages;
        return error;
      });

  Future<void> _addSubjects(Map<String, dynamic> stage) async {
    final names = await showDialog<List<String>>(
      context: context,
      builder: (_) => _AddSubjectsDialog(stageName: '${stage['name']}'),
    );
    if (names == null) return;
    await _changeSubjects(stage['id'] as String, (subjects) {
      final existing = {
        for (final s in subjects) '${s['name']}'.toLowerCase(),
      };
      final fresh =
      names.where((n) => !existing.contains(n.toLowerCase())).toList();
      if (fresh.isEmpty) return 'Those subjects are already added.';
      for (final name in fresh) {
        subjects.add({
          'id': _newId(),
          'name': name,
          'code': '',
          'compulsory': true,
          'levelIds': <String>[], // empty = all levels
          'scaleId': null, // null = use the stage's grading
        });
      }
      return null;
    });
  }

  Future<void> _editSubject(Map<String, dynamic> stage,
      Map<String, dynamic> subject, List<Map<String, dynamic>> scales) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SubjectDialog(
          subject: subject, levels: mapsOf(stage['levels']), scales: scales),
    );
    if (result == null) return;
    await _changeSubjects(stage['id'] as String, (subjects) {
      final index = subjects.indexWhere((s) => s['id'] == subject['id']);
      if (index < 0) return 'That subject no longer exists.';
      if (subjects.any((s) =>
      s['id'] != subject['id'] &&
          '${s['name']}'.toLowerCase() ==
              '${result['name']}'.toLowerCase())) {
        return 'A subject with that name already exists.';
      }
      subjects[index] = {...subjects[index], ...result};
      return null;
    });
  }

  Future<void> _deleteSubject(
      Map<String, dynamic> stage, Map<String, dynamic> subject) async {
    if (!await _confirm('Delete ${subject['name']}?',
        'It will be removed from ${stage['name']}.')) {
      return;
    }
    await _changeSubjects(stage['id'] as String, (subjects) {
      subjects.removeWhere((s) => s['id'] == subject['id']);
      return null;
    });
  }

  // ------------------------------------------------------------ grading
  Future<void> _editScale(String curriculum,
      [Map<String, dynamic>? scale]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ScaleDialog(scale: scale, curriculum: curriculum),
    );
    if (result == null) return;
    final id = scale == null ? _newId() : scale['id'] as String;
    await _change((plan) {
      final scales = mapsOf(plan['scales']);
      if (scales.any((s) =>
      s['id'] != id &&
          '${s['name']}'.toLowerCase() ==
              '${result['name']}'.toLowerCase())) {
        return 'A grading scale with that name already exists.';
      }
      final index = scales.indexWhere((s) => s['id'] == id);
      if (scale != null && index < 0) return 'That scale no longer exists.';
      if (index < 0) {
        scales.add({'id': id, ...result});
      } else {
        scales[index] = {'id': id, ...result};
      }
      plan['scales'] = scales;
      return null;
    });
  }

  Future<void> _deleteScale(Map<String, dynamic> scale) async {
    if (!await _confirm(
        'Delete ${scale['name']}?', 'This cannot be undone.')) {
      return;
    }
    await _change((plan) {
      final inUse = mapsOf(plan['stages']).any((stage) =>
      stage['scaleId'] == scale['id'] ||
          mapsOf(stage['subjects']).any((s) => s['scaleId'] == scale['id']));
      if (inUse) {
        return 'A stage or subject uses this scale. Change that first.';
      }
      plan['scales'] = mapsOf(plan['scales'])
        ..removeWhere((s) => s['id'] == scale['id']);
      return null;
    }, 'Grading scale deleted.');
  }

  // ----------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _orgStream,
      builder: (context, org) =>
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _planStream,
            builder: (context, snap) {
              final error = org.error ?? snap.error;
              if (error != null) {
                return Center(
                  child: Text(
                      'Could not load the curriculum: $error\n'
                          'Open another page and come back to try again.',
                      textAlign: TextAlign.center),
                );
              }
              if (!org.hasData || !snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final school = org.data!.data() ?? {};
              final curriculum = '${school['curriculum'] ?? ''}';
              final country = '${school['country'] ?? ''}';
              final plan = snap.data!.data() ?? {};
              final stages = mapsOf(plan['stages']);
              final scales = mapsOf(plan['scales']);

              return DefaultTabController(
                length: 2,
                child: Column(children: [
                  if (_busy) const LinearProgressIndicator(),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    title: Text(
                      curriculum.isEmpty ? 'No curriculum assigned' : curriculum,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    subtitle: const Text('Curriculum set by the platform owner'),
                  ),
                  const TabBar(tabs: [
                    Tab(text: 'Stages & subjects'),
                    Tab(text: 'Grading'),
                  ]),
                  Expanded(
                    child: TabBarView(children: [
                      _stagesTab(
                          stages, scales, _suggestedStages(curriculum, country)),
                      _gradingTab(scales, curriculum),
                    ]),
                  ),
                ]),
              );
            },
          ),
    );
  }

  Widget _stagesTab(
      List<Map<String, dynamic>> stages,
      List<Map<String, dynamic>> scales,
      Map<String, List<String>> suggestions,
      ) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Wrap(spacing: 10, runSpacing: 10, children: [
          FilledButton.icon(
            onPressed: _busy ? null : () => _editStage(scales),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add stage'),
          ),
          if (stages.isEmpty && suggestions.isNotEmpty)
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _addSuggested(suggestions),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Use suggested stages'),
            ),
        ]),
        const SizedBox(height: 16),
        if (scales.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Tip: create a grading scale on the Grading tab, '
                'then choose it as each stage\'s default.'),
          ),
        if (stages.isEmpty) const Text('No stages yet.'),
        for (final stage in stages) _stageCard(stage, scales),
      ],
    );
  }

  Widget _stageCard(
      Map<String, dynamic> stage, List<Map<String, dynamic>> scales) {
    final levels = mapsOf(stage['levels']);
    final subjects = mapsOf(stage['subjects']);
    final levelNames = {for (final l in levels) l['id']: '${l['name']}'};
    final defaultScale = scaleById(scales, stage['scaleId']);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        key: PageStorageKey('stage-${stage['id']}'),
        title: Text('${stage['name']}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${levels.map((l) => l['name']).join(', ')}\n'
            '${subjects.length} subjects · Default grading: '
            '${defaultScale?['name'] ?? 'not set'}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonal(
              onPressed: _busy ? null : () => _addSubjects(stage),
              child: const Text('Add subjects'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _editStage(scales, stage),
              child: const Text('Edit stage'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _deleteStage(stage),
              child: const Text('Delete stage'),
            ),
          ]),
          for (final subject in subjects)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${subject['code'] ?? ''}'.isEmpty
                  ? '${subject['name']}'
                  : '${subject['name']} (${subject['code']})'),
              subtitle: Text([
                subject['compulsory'] == false ? 'Elective' : 'Compulsory',
                stringsOf(subject['levelIds']).isEmpty
                    ? 'All levels'
                    : stringsOf(subject['levelIds'])
                    .map((id) => levelNames[id] ?? '')
                    .join(', '),
                'Grading: ${scaleById(scales, subject['scaleId'] ?? stage['scaleId'])?['name'] ?? 'not set'}',
              ].join(' · ')),
              onTap:
              _busy ? null : () => _editSubject(stage, subject, scales),
              trailing: IconButton(
                tooltip: 'Delete subject',
                icon: const Icon(Icons.delete_outline),
                onPressed:
                _busy ? null : () => _deleteSubject(stage, subject),
              ),
            ),
        ],
      ),
    );
  }

  Widget _gradingTab(List<Map<String, dynamic>> scales, String curriculum) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _busy ? null : () => _editScale(curriculum),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Create grading scale'),
          ),
        ),
        const SizedBox(height: 16),
        if (scales.isEmpty) const Text('No grading scales yet.'),
        for (final scale in scales)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              title: Text('${scale['name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(describeBands(mapsOf(scale['bands']))),
              onTap: _busy ? null : () => _editScale(curriculum, scale),
              trailing: IconButton(
                tooltip: 'Delete scale',
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy ? null : () => _deleteScale(scale),
              ),
            ),
          ),
      ],
    );
  }
}

// --------------------------------------------------------------- dialogs
class _StageInput {
  const _StageInput(this.name, this.levels, this.scaleId);
  final String name;
  final List<String> levels;
  final String? scaleId;
}

Widget _scalePicker(String label, String? value, String emptyText,
    List<Map<String, dynamic>> scales, ValueChanged<String?> onChanged) =>
    DropdownButtonFormField<String?>(
      value: scaleById(scales, value) == null ? null : value,
      isExpanded: true,
      decoration: _decoration(label),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(emptyText)),
        for (final s in scales)
          DropdownMenuItem<String?>(
              value: s['id'] as String, child: Text('${s['name']}')),
      ],
      onChanged: onChanged,
    );

List<Widget> _dialogActions(BuildContext context, VoidCallback onSave) => [
  TextButton(
      onPressed: () => Navigator.pop(context),
      child: const Text('Cancel')),
  FilledButton(onPressed: onSave, child: const Text('Save')),
];

class _StageDialog extends StatefulWidget {
  const _StageDialog({required this.stage, required this.scales});
  final Map<String, dynamic>? stage;
  final List<Map<String, dynamic>> scales;

  @override
  State<_StageDialog> createState() => _StageDialogState();
}

class _StageDialogState extends State<_StageDialog> {
  late final _name =
  TextEditingController(text: '${widget.stage?['name'] ?? ''}');
  late final _levels = TextEditingController(
      text: mapsOf(widget.stage?['levels']).map((l) => l['name']).join('\n'));
  late String? _scaleId = widget.stage?['scaleId'] as String?;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _levels.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final levels = _lines(_levels.text);
    if (name.isEmpty || levels.isEmpty) {
      setState(() => _error = 'Enter a name and at least one year level.');
      return;
    }
    Navigator.pop(context, _StageInput(name, levels, _scaleId));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.stage == null ? 'Add stage' : 'Edit stage'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: _name,
              decoration: _decoration('Stage name')),
          const SizedBox(height: 12),
          TextField(
            controller: _levels,
            minLines: 3,
            maxLines: 8,
            decoration: _decoration('Year levels',
                'One per line. Rename and remove levels in separate saves.'),
          ),
          const SizedBox(height: 12),
          _scalePicker('Default grading', _scaleId, 'Not set',
              widget.scales, (v) => setState(() => _scaleId = v)),
          if (_error != null)
            Text(_error!,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.error)),
        ]),
      ),
    ),
    actions: _dialogActions(context, _save),
  );
}

class _AddSubjectsDialog extends StatefulWidget {
  const _AddSubjectsDialog({required this.stageName});
  final String stageName;

  @override
  State<_AddSubjectsDialog> createState() => _AddSubjectsDialogState();
}

class _AddSubjectsDialogState extends State<_AddSubjectsDialog> {
  final _names = TextEditingController();

  @override
  void dispose() {
    _names.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Add subjects to ${widget.stageName}'),
    content: SizedBox(
      width: 440,
      child: TextField(
        controller: _names,
        minLines: 6,
        maxLines: 10,
        decoration: _decoration('Subjects',
            'One per line. They start as compulsory, at all levels.'),
      ),
    ),
    actions: _dialogActions(context, () {
      final names = _lines(_names.text);
      if (names.isNotEmpty) Navigator.pop(context, names);
    }),
  );
}

class _SubjectDialog extends StatefulWidget {
  const _SubjectDialog(
      {required this.subject, required this.levels, required this.scales});
  final Map<String, dynamic> subject;
  final List<Map<String, dynamic>> levels, scales;

  @override
  State<_SubjectDialog> createState() => _SubjectDialogState();
}

class _SubjectDialogState extends State<_SubjectDialog> {
  late final _name =
  TextEditingController(text: '${widget.subject['name'] ?? ''}');
  late final _code =
  TextEditingController(text: '${widget.subject['code'] ?? ''}');
  late bool _compulsory = widget.subject['compulsory'] != false;
  late final Set<String> _levelIds =
  stringsOf(widget.subject['levelIds']).toSet();
  late String? _scaleId = widget.subject['scaleId'] as String?;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit subject'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
                controller: _name,
                decoration: _decoration('Subject name')),
            const SizedBox(height: 12),
            TextField(
                controller: _code,
                decoration: _decoration('Subject code (optional)')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Compulsory'),
              value: _compulsory,
              onChanged: (v) => setState(() => _compulsory = v),
            ),
            const Text('Taught at (select none for all levels)'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final level in widget.levels)
                FilterChip(
                  label: Text('${level['name']}'),
                  selected: _levelIds.contains(level['id']),
                  onSelected: (on) => setState(() {
                    final id = level['id'] as String;
                    on ? _levelIds.add(id) : _levelIds.remove(id);
                  }),
                ),
            ]),
            const SizedBox(height: 16),
            _scalePicker('Grading', _scaleId, 'Use stage default',
                widget.scales, (v) => setState(() => _scaleId = v)),
          ],
        ),
      ),
    ),
    actions: _dialogActions(context, () {
      final name = _name.text.trim();
      if (name.isEmpty) return;
      Navigator.pop<Map<String, dynamic>>(context, {
        'name': name,
        'code': _code.text.trim(),
        'compulsory': _compulsory,
        'levelIds': _levelIds.toList(),
        'scaleId': _scaleId,
      });
    }),
  );
}