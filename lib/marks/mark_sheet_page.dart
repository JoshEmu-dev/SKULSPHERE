import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../academics/academic_data.dart';
import 'student_marks_view.dart';

class MarkSheetPage extends StatefulWidget {
  const MarkSheetPage(
      {super.key, required this.organizationId, this.homeroomOnly = false});

  final String organizationId;
  final bool homeroomOnly;

  @override
  State<MarkSheetPage> createState() => _MarkSheetPageState();
}

class _Setup {
  _Setup(this.classes, this.plan, this.calendar);
  final List<Doc> classes;
  final Map<String, dynamic> plan, calendar;
}

class _Sheet {
  _Sheet(this.students, this.marks);
  final List<Doc> students;
  final Map<String, Map<String, dynamic>> marks; // "student_subject"
}

class _MarkSheetPageState extends State<MarkSheetPage> {
  String? _classId, _termId, _assessmentId;
  int _version = 0; // changes when the latest marks are requested

  Future<_Setup> _load() async {
    final org = orgRef(widget.organizationId);
    var classes = (await org.collection('classes').orderBy('name').get()).docs;
    if (widget.homeroomOnly) {
      final uid = FirebaseAuth.instance.currentUser!.uid;
      classes =
          classes.where((c) => c.data()['homeroomUid'] == uid).toList();
    }
    final plan = await org.collection('academic').doc('curriculum').get();
    final calendar = await org.collection('academic').doc('calendar').get();
    return _Setup(classes, plan.data() ?? {}, calendar.data() ?? {});
  }

  Future<_Sheet> _loadSheet(String termId) async {
    final org = orgRef(widget.organizationId);
    final students = await org
        .collection('students')
        .where('classId', isEqualTo: _classId)
        .get();
    final marks = await org
        .collection('marks')
        .where('termId', isEqualTo: termId)
        .get();
    final active = students.docs
        .where((s) => (s.data()['status'] ?? 'active') == 'active')
        .toList()
      ..sort((a, b) =>
          '${a.data()['fullName']}'.compareTo('${b.data()['fullName']}'));
    return _Sheet(active, {
      for (final m in marks.docs)
        if (m.data()['assessmentId'] == _assessmentId)
          '${m.data()['studentId']}_${m.data()['subjectId']}': m.data(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Loader<_Setup>(
      load: _load,
      builder: (context, setup, reload) {
        final classes = {
          for (final c in setup.classes) c.id: '${c.data()['name']}',
        };
        final terms = termOptions(setup.calendar);
        final assessments = assessmentOptions(setup.calendar);
        final termId = terms.containsKey(_termId)
            ? _termId
            : setup.calendar['currentTermId'] as String?;
        Doc? selected;
        for (final c in setup.classes) {
          if (c.id == _classId) selected = c;
        }
        final ready = selected != null &&
            terms.containsKey(termId) &&
            assessments.containsKey(_assessmentId);

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            pageTitle(context, 'Mark Sheets'),
            const SizedBox(height: 16),
            if (classes.isEmpty)
              Text(widget.homeroomOnly
                  ? 'You are not set as homeroom tutor for any class.'
                  : 'No classes yet.'),
            if (terms.isEmpty || assessments.isEmpty)
              const Text('Add terms and assessments on Academic Calendar.'),
            Wrap(spacing: 12, runSpacing: 12, children: [
              pickOne('Class', _classId, classes,
                      (v) => setState(() => _classId = v)),
              pickOne('Term', termId, terms,
                      (v) => setState(() => _termId = v)),
              pickOne('Assessment', _assessmentId, assessments,
                      (v) => setState(() => _assessmentId = v)),
              OutlinedButton.icon(
                onPressed: () => setState(() => _version++),
                icon: const Icon(Icons.refresh),
                label: const Text('Show latest'),
              ),
            ]),
            const SizedBox(height: 16),
            if (ready)
              Loader<_Sheet>(
                key: ValueKey('$_classId-$termId-$_assessmentId-$_version'),
                load: () => _loadSheet(termId!),
                builder: (context, sheet, _) => _table(
                  sheet,
                  subjectsForLevel(setup.plan, selected!.data()['levelId']),
                  '${classes[_classId]} · ${terms[termId]} · '
                      '${assessments[_assessmentId]}',
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _table(
      _Sheet sheet, List<Map<String, dynamic>> subjects, String title) {
    if (sheet.students.isEmpty) {
      return const Text('No active students in this class.');
    }
    if (subjects.isEmpty) {
      return const Text('No subjects for this class on the Curriculum page.');
    }
    String cell(Doc s, Map<String, dynamic> subject) =>
        markText(sheet.marks['${s.id}_${subject['id']}']);

    // Tab-separated text pastes into Excel or Google Sheets. Cells that
    // could be read as formulas are made plain text.
    String safe(String v) {
      final clean = v.replaceAll(RegExp(r'[\t\r\n]'), ' ');
      return RegExp(r'^[=+\-@]').hasMatch(clean) ? "'$clean" : clean;
    }

    final text = [
      safe(title),
      ['Student', for (final s in subjects) safe('${s['name']}')].join('\t'),
      for (final student in sheet.students)
        [
          safe('${student.data()['fullName']}'),
          for (final s in subjects) safe(cell(student, s)),
        ].join('\t'),
    ].join('\n');

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: text));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('Copied. Paste into Excel to print.')));
          }
        },
        icon: const Icon(Icons.copy, size: 18),
        label: const Text('Copy for Excel'),
      ),
      const SizedBox(height: 8),
      const Text('Click a student name to see all their marks.'),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: [
            const DataColumn(label: Text('Student')),
            for (final s in subjects) DataColumn(label: Text('${s['name']}')),
          ],
          rows: [
            for (final student in sheet.students)
              DataRow(cells: [
                DataCell(
                  Text('${student.data()['fullName']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => showStudentMarks(
                    context,
                    organizationId: widget.organizationId,
                    studentId: student.id,
                    studentName: '${student.data()['fullName']}',
                    classId: _classId,
                  ),
                ),
                for (final s in subjects) DataCell(Text(cell(student, s))),
              ]),
          ],
        ),
      ),
    ]);
  }
}