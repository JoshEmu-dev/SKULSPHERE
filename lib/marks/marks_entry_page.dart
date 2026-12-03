// Save as: lib/marks/marks_entry_page.dart
// For the TEACHER workspace. Teachers see only their allocated subjects.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../academics/academic_data.dart';
import '../curriculum/grading.dart';

class MarksEntryPage extends StatefulWidget {
  const MarksEntryPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<MarksEntryPage> createState() => _MarksEntryPageState();
}

class _Setup {
  _Setup(this.allocations, this.classes, this.plan, this.calendar);
  final List<Doc> allocations;
  final Map<String, Map<String, dynamic>> classes;
  final Map<String, dynamic> plan, calendar;
}

class _MarksEntryPageState extends State<MarksEntryPage> {
  String? _allocationId, _termId, _assessmentId;

  Future<_Setup> _load() async {
    final org = orgRef(widget.organizationId);
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final allocations = await org
        .collection('allocations')
        .where('teacherUid', isEqualTo: uid)
        .get();
    final classes = await org.collection('classes').get();
    final plan = await org.collection('academic').doc('curriculum').get();
    final calendar = await org.collection('academic').doc('calendar').get();
    return _Setup(
      allocations.docs,
      {for (final c in classes.docs) c.id: c.data()},
      plan.data() ?? {},
      calendar.data() ?? {},
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<_Setup>(
      load: _load,
      builder: (context, setup, reload) {
        // Build "Class · Subject" choices from this teacher's allocations.
        final choices = <String, String>{};
        final details = <String, (Map<String, dynamic>, Map<String, dynamic>)>{};
        for (final a in setup.allocations) {
          final schoolClass = setup.classes[a.data()['classId']];
          if (schoolClass == null) continue;
          for (final s
          in subjectsForLevel(setup.plan, schoolClass['levelId'])) {
            if (s['id'] != a.data()['subjectId']) continue;
            choices[a.id] = '${schoolClass['name']} · ${s['name']}';
            details[a.id] = (a.data(), s);
          }
        }

        final terms = termOptions(setup.calendar);
        final assessments = assessmentOptions(setup.calendar);
        final termId = terms.containsKey(_termId)
            ? _termId
            : setup.calendar['currentTermId'] as String?;
        final chosen = details[_allocationId];
        final ready = chosen != null &&
            terms.containsKey(termId) &&
            assessments.containsKey(_assessmentId);

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            pageTitle(context, 'Enter Marks'),
            const SizedBox(height: 16),
            if (choices.isEmpty)
              const Text('No subjects are assigned to you yet. Ask the school '
                  'admin to use Teaching Allocation.'),
            if (terms.isEmpty || assessments.isEmpty)
              const Text('The school admin must add terms and assessments on '
                  'Academic Calendar.'),
            Wrap(spacing: 12, runSpacing: 12, children: [
              pickOne('Class and subject', _allocationId, choices,
                      (v) => setState(() => _allocationId = v), width: 320),
              pickOne('Term', termId, terms,
                      (v) => setState(() => _termId = v)),
              pickOne('Assessment', _assessmentId, assessments,
                      (v) => setState(() => _assessmentId = v)),
            ]),
            const SizedBox(height: 8),
            const Text('Save before changing a choice above, or unsaved '
                'scores will be lost.'),
            const SizedBox(height: 16),
            if (ready)
              _ScoreSheet(
                key: ValueKey('$_allocationId-$termId-$_assessmentId'),
                organizationId: widget.organizationId,
                classId: '${chosen!.$1['classId']}',
                subject: chosen.$2,
                plan: setup.plan,
                termId: termId!,
                termName: terms[termId]!,
                assessmentId: _assessmentId!,
                assessmentName: assessments[_assessmentId]!,
              ),
          ],
        );
      },
    );
  }
}

class _ScoreSheet extends StatefulWidget {
  const _ScoreSheet({
    super.key,
    required this.organizationId,
    required this.classId,
    required this.subject,
    required this.plan,
    required this.termId,
    required this.termName,
    required this.assessmentId,
    required this.assessmentName,
  });

  final String organizationId, classId, termId, termName;
  final String assessmentId, assessmentName;
  final Map<String, dynamic> subject, plan;

  @override
  State<_ScoreSheet> createState() => _ScoreSheetState();
}

class _ScoreSheetState extends State<_ScoreSheet> {
  final _outOf = TextEditingController(text: '100');
  final _scores = <String, TextEditingController>{};
  List<Doc>? _students;
  Map<String, Map<String, dynamic>> _saved = {}; // student ID -> mark
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final org = orgRef(widget.organizationId);
      final students = await org
          .collection('students')
          .where('classId', isEqualTo: widget.classId)
          .get();
      // Filtered further here, so no extra Firestore index is needed.
      final marks = await org
          .collection('marks')
          .where('subjectId', isEqualTo: widget.subject['id'])
          .get();
      if (!mounted) return;
      final list = students.docs
          .where((s) => (s.data()['status'] ?? 'active') == 'active')
          .toList()
        ..sort((a, b) => '${a.data()['fullName']}'
            .compareTo('${b.data()['fullName']}'));
      _saved = {
        for (final m in marks.docs)
          if (m.data()['termId'] == widget.termId &&
              m.data()['assessmentId'] == widget.assessmentId)
            '${m.data()['studentId']}': m.data(),
      };
      for (final s in list) {
        final score = _saved[s.id]?['score'] as num?;
        _scores[s.id] = TextEditingController(
            text: score == null ? '' : formatNumber(score));
        // Keep the exact stored value, not the shortened display.
        if (score != null) _scores[s.id]!.text = '$score';
        final outOf = _saved[s.id]?['outOf'];
        if (outOf != null) _outOf.text = '$outOf';
      }
      setState(() => _students = list);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load the class: $e');
    }
  }

  @override
  void dispose() {
    _outOf.dispose();
    for (final c in _scores.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// A mark entered while the student was in another class cannot be changed.
  bool _locked(String studentId) =>
      _saved[studentId] != null &&
          _saved[studentId]!['classId'] != widget.classId;

  /// The score typed for a student, if it is valid.
  num? _valid(String studentId) {
    final outOf = num.tryParse(_outOf.text.trim());
    final score = num.tryParse(_scores[studentId]!.text.trim());
    if (outOf == null || !(outOf > 0) || score == null) return null;
    return score >= 0 && score <= outOf ? score : null;
  }

  Map<String, dynamic>? _grade(num score) => gradeForSubject(widget.plan,
      '${widget.subject['id']}', score * 100 / num.parse(_outOf.text.trim()));

  Future<void> _save() async {
    final outOf = num.tryParse(_outOf.text.trim());
    final invalid = _students!.any((s) =>
    !_locked(s.id) &&
        _scores[s.id]!.text.trim().isNotEmpty &&
        _valid(s.id) == null);
    if (outOf == null || !(outOf > 0) || invalid) {
      setState(() => _error =
      'Check "Marked out of" and every score. Nothing was saved.');
      return;
    }
    final hasScale = _grade(0) != null;
    if (!hasScale) {
      setState(() => _error = 'This subject has no grading scale. Ask the '
          'school admin to set one on the Curriculum page.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });

    final marks = orgRef(widget.organizationId).collection('marks');
    final changes = <String, Map<String, dynamic>?>{}; // null = delete
    for (final s in _students!) {
      if (_locked(s.id)) continue;
      final old = _saved[s.id];
      final score = _valid(s.id);
      if (score == null) {
        if (old != null) changes[s.id] = null;
        continue;
      }
      // Unchanged marks keep the grade they were saved with.
      if (old != null && old['score'] == score && old['outOf'] == outOf) {
        continue;
      }
      final band = _grade(score)!;
      changes[s.id] = {
        'studentId': s.id,
        'classId': widget.classId,
        'subjectId': widget.subject['id'],
        'subjectName': widget.subject['name'],
        'termId': widget.termId,
        'termName': widget.termName,
        'assessmentId': widget.assessmentId,
        'assessmentName': widget.assessmentName,
        'score': score,
        'outOf': outOf,
        'percent': score * 100 / outOf,
        'grade': band['grade'],
        'remark': band['remark'] ?? '',
        'released': false,
        'enteredBy': FirebaseAuth.instance.currentUser!.uid,
      };
    }

    // Saved one by one: Firestore limits rule checks in a batch.
    var failed = 0;
    Object? reason;
    await Future.wait([
      for (final e in changes.entries)
            () async {
          final ref = marks.doc(markId(e.key, widget.termId,
              widget.assessmentId, '${widget.subject['id']}'));
          try {
            if (e.value == null) {
              await ref.delete();
              _saved.remove(e.key);
            } else {
              await ref.set(
                  {...e.value!, 'updatedAt': FieldValue.serverTimestamp()});
              _saved[e.key] = e.value!;
            }
          } catch (error) {
            failed++;
            reason = error;
          }
        }(),
    ]);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (failed > 0) {
        _error = '$failed mark(s) were NOT saved. Press Save again. $reason';
      }
    });
    if (failed == 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(changes.isEmpty
              ? 'No changes to save.'
              : '${changes.length} change(s) saved.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final errorStyle = TextStyle(color: Theme.of(context).colorScheme.error);
    if (_students == null) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : Text(_error!, style: errorStyle);
    }
    if (_students!.isEmpty) {
      return const Text('No active students in this class.');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 180,
        child: TextField(
          controller: _outOf,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
              labelText: 'Marked out of', border: OutlineInputBorder()),
        ),
      ),
      const SizedBox(height: 8),
      const Text('Leave a score blank if there is no mark, for example when '
          'a student does not take this elective. Clearing a score deletes it.'),
      const SizedBox(height: 8),
      for (final s in _students!) _studentRow(s),
      if (_error != null) Text(_error!, style: errorStyle),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save_outlined),
        label: Text(_saving ? 'Saving...' : 'Save marks'),
      ),
    ]);
  }

  Widget _studentRow(Doc s) {
    final score = _valid(s.id);
    final typed = _scores[s.id]!.text.trim().isNotEmpty;
    final saved = _saved[s.id];
    final unchanged = saved != null &&
        saved['score'] == score &&
        '${saved['outOf']}' == _outOf.text.trim();
    final grade = unchanged || _locked(s.id)
        ? '${saved?['grade'] ?? ''}'
        : (score == null ? '' : '${_grade(score)?['grade'] ?? '-'}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(
          child: Text('${s.data()['fullName']}\n'
              '${s.data()['admissionNumber'] ?? ''}'),
        ),
        SizedBox(
          width: 110,
          child: TextField(
            controller: _scores[s.id],
            enabled: !_saving && !_locked(s.id),
            keyboardType:
            const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Score',
              isDense: true,
              border: const OutlineInputBorder(),
              errorText: typed && score == null && !_locked(s.id)
                  ? 'Invalid'
                  : null,
            ),
          ),
        ),
        SizedBox(
            width: 60,
            child: Text(grade,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800))),
      ]),
    );
  }
}