// Save as: lib/marks/student_marks_view.dart
// All of one student's marks, in every subject.
import 'package:flutter/material.dart';

import '../academics/academic_data.dart';

void showStudentMarks(
    BuildContext context, {
      required String organizationId,
      required String studentId,
      required String studentName,
      required String? classId,
    }) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Marks · $studentName'),
      content: SizedBox(
        width: 640,
        height: 520,
        child: _StudentMarks(organizationId, studentId, classId),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

class _StudentMarks extends StatefulWidget {
  const _StudentMarks(this.organizationId, this.studentId, this.classId);
  final String organizationId, studentId;
  final String? classId;

  @override
  State<_StudentMarks> createState() => _StudentMarksState();
}

class _Data {
  _Data(this.marks, this.calendar, this.subjects);
  final List<Map<String, dynamic>> marks;
  final Map<String, dynamic> calendar;
  final List<Map<String, dynamic>> subjects; // of the current class
}

class _StudentMarksState extends State<_StudentMarks> {
  String? _termId, _assessmentId;

  Future<_Data> _load() async {
    final org = orgRef(widget.organizationId);
    final marks = await org
        .collection('marks')
        .where('studentId', isEqualTo: widget.studentId)
        .get();
    final calendar = await org.collection('academic').doc('calendar').get();
    var subjects = <Map<String, dynamic>>[];
    if (widget.classId != null) {
      final schoolClass =
      await org.collection('classes').doc(widget.classId).get();
      final plan = await org.collection('academic').doc('curriculum').get();
      subjects = subjectsForLevel(
          plan.data() ?? {}, schoolClass.data()?['levelId']);
    }
    return _Data([for (final m in marks.docs) m.data()],
        calendar.data() ?? {}, subjects);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<_Data>(
      load: _load,
      builder: (context, data, _) {
        const all = 'all';
        final terms = termOptions(data.calendar);
        final assessments = assessmentOptions(data.calendar);
        final termId = _termId ??
            (data.calendar['currentTermId'] as String?) ??
            all;
        final assessmentId = _assessmentId ?? all;
        final shown = data.marks
            .where((m) =>
        (termId == all || m['termId'] == termId) &&
            (assessmentId == all || m['assessmentId'] == assessmentId))
            .toList()
          ..sort((a, b) =>
              '${a['subjectName']}'.compareTo('${b['subjectName']}'));

        // "Not entered" only makes sense for the current term: earlier
        // terms may have been in a different class.
        final showMissing = termId == data.calendar['currentTermId'];
        final marked = {for (final m in shown) m['subjectId']};
        final missing = showMissing
            ? data.subjects.where((s) => !marked.contains(s['id'])).toList()
            : <Map<String, dynamic>>[];

        return ListView(children: [
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 12, children: [
            pickOne('Year and term', termId,
                {all: 'All terms', ...terms},
                    (v) => setState(() => _termId = v)),
            pickOne('Assessment', assessmentId,
                {all: 'All assessments', ...assessments},
                    (v) => setState(() => _assessmentId = v)),
          ]),
          const SizedBox(height: 12),
          if (shown.isEmpty && missing.isEmpty)
            const Text('No marks recorded for this selection.'),
          for (final m in shown)
            ListTile(
              dense: true,
              title: Text('${m['subjectName']}'),
              subtitle: Text(
                  '${terms[m['termId']] ?? m['termName']} · '
                      '${assessments[m['assessmentId']] ?? m['assessmentName']}\n'
                      'Score ${m['score']} out of ${m['outOf']}'
                      '${'${m['remark'] ?? ''}'.isEmpty ? '' : ' · ${m['remark']}'}'),
              trailing: Text(markText(m),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          for (final s in missing)
            ListTile(
              dense: true,
              title: Text('${s['name']}'),
              subtitle: s['compulsory'] == false
                  ? const Text('Elective')
                  : null,
              trailing: const Text('Not entered'),
            ),
        ]);
      },
    );
  }
}