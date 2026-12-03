// Save as: lib/calendar/academic_calendar_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../academics/academic_data.dart';
import '../curriculum/grading.dart' show mapsOf;

/// Academic years, terms and the list of assessments marks are entered for.
class AcademicCalendarPage extends StatefulWidget {
  const AcademicCalendarPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<AcademicCalendarPage> createState() => _AcademicCalendarPageState();
}

class _AcademicCalendarPageState extends State<AcademicCalendarPage> {
  late final _ref = orgRef(widget.organizationId)
      .collection('academic')
      .doc('calendar');

  String _newId() => FirebaseFirestore.instance.collection('ids').doc().id;

  Future<void> _change(void Function(Map<String, dynamic>) change) async {
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_ref);
        final data = Map<String, dynamic>.from(snap.data() ?? {});
        change(data);
        tx.set(_ref, data);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    }
  }

  /// A small form. Returns the entered values, or null if cancelled.
  Future<List<String>?> _ask(
      String title, List<String> labels, List<String> initial) {
    return showDialog<List<String>>(
      context: context,
      builder: (_) =>
          _TextDialog(title: title, labels: labels, initial: initial),
    );
  }

  Future<void> _editTerm([Map<String, dynamic>? term]) async {
    final v = await _ask(
      term == null ? 'Add term' : 'Edit term',
      ['Academic year (e.g. 2026 or 2026/2027)', 'Term name (e.g. Term 1)'],
      ['${term?['year'] ?? DateTime.now().year}', '${term?['name'] ?? ''}'],
    );
    if (v == null) return;
    final id = term?['id'] ?? _newId();
    await _change((data) {
      final terms = mapsOf(data['terms']);
      final index = terms.indexWhere((t) => t['id'] == id);
      final value = {'id': id, 'year': v[0], 'name': v[1]};
      if (index < 0) {
        terms.add(value);
        data['currentTermId'] ??= id;
      } else {
        terms[index] = value;
      }
      data['terms'] = terms;
    });
  }

  Future<void> _editAssessment([Map<String, dynamic>? item]) async {
    final v = await _ask(
      item == null ? 'Add assessment' : 'Rename assessment',
      ['Assessment name (e.g. Mid Term Test)'],
      ['${item?['name'] ?? ''}'],
    );
    if (v == null) return;
    final id = item?['id'] ?? _newId();
    await _change((data) {
      final list = mapsOf(data['assessments']);
      final index = list.indexWhere((a) => a['id'] == id);
      final value = {'id': id, 'name': v[0]};
      index < 0 ? list.add(value) : list[index] = value;
      data['assessments'] = list;
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _ref.snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Could not load: ${snap.error}'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snap.data!.data() ?? {};
        final terms = mapsOf(data['terms']);
        final assessments = mapsOf(data['assessments']);

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            pageTitle(context, 'Academic Calendar'),
            const SizedBox(height: 16),
            _heading('Years and terms', 'Add term', () => _editTerm()),
            if (terms.isEmpty) const Text('No terms yet.'),
            for (final t in terms)
              Card(
                child: ListTile(
                  title: Text('${t['year']} · ${t['name']}'),
                  subtitle: data['currentTermId'] == t['id']
                      ? const Text('Current term')
                      : null,
                  trailing: Wrap(children: [
                    if (data['currentTermId'] != t['id'])
                      TextButton(
                        onPressed: () => _change(
                                (d) => d['currentTermId'] = t['id']),
                        child: const Text('Make current'),
                      ),
                    IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _editTerm(t),
                    ),
                  ]),
                ),
              ),
            const SizedBox(height: 24),
            _heading('Assessments', 'Add assessment', () => _editAssessment()),
            if (assessments.isEmpty)
              const Text('Add the tests and exams that receive marks, e.g. '
                  'Mid Term Test and End of Term Exam.'),
            for (final a in assessments)
              Card(
                child: ListTile(
                  title: Text('${a['name']}'),
                  trailing: IconButton(
                    tooltip: 'Rename',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _editAssessment(a),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _heading(String title, String button, VoidCallback onPressed) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700))),
          FilledButton.tonal(onPressed: onPressed, child: Text(button)),
        ]),
      );
}

class _TextDialog extends StatefulWidget {
  const _TextDialog(
      {required this.title, required this.labels, required this.initial});
  final String title;
  final List<String> labels, initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controllers = [
    for (final v in widget.initial) TextEditingController(text: v),
  ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < _controllers.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextField(
              controller: _controllers[i],
              decoration: InputDecoration(
                  labelText: widget.labels[i],
                  border: const OutlineInputBorder()),
            ),
          ),
      ]),
    ),
    actions: [
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          final values = [for (final c in _controllers) c.text.trim()];
          if (values.every((v) => v.isNotEmpty)) {
            Navigator.pop(context, values);
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}