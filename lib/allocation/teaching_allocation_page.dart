// Save as: lib/allocation/teaching_allocation_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../academics/academic_data.dart';

class TeachingAllocationPage extends StatefulWidget {
  const TeachingAllocationPage({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<TeachingAllocationPage> createState() => _TeachingAllocationPageState();
}

class _Data {
  _Data(this.classes, this.staff, this.allocations, this.plan);
  final List<Doc> classes, staff, allocations;
  final Map<String, dynamic> plan;
}

class _TeachingAllocationPageState extends State<TeachingAllocationPage> {
  String? _classId;
  bool _saving = false;

  Future<_Data> _load() async {
    final org = orgRef(widget.organizationId);
    final classes = await org.collection('classes').orderBy('name').get();
    final staff = await org.collection('staff').orderBy('fullName').get();
    final allocations = await org.collection('allocations').get();
    final plan = await org.collection('academic').doc('curriculum').get();
    return _Data(
        classes.docs, staff.docs, allocations.docs, plan.data() ?? {});
  }

  Future<void> _assign(Doc schoolClass, Map<String, dynamic> subject,
      Doc? teacher, VoidCallback reload) async {
    setState(() => _saving = true);
    final subjectId = '${subject['id']}';
    final ref = orgRef(widget.organizationId)
        .collection('allocations')
        .doc(allocationId(schoolClass.id, subjectId));
    try {
      if (teacher == null) {
        await ref.delete();
      } else {
        await ref.set({
          'classId': schoolClass.id,
          'subjectId': subjectId,
          'teacherStaffId': teacher.id,
          'teacherUid': teacher.data()['userId'],
          'teacherName': teacher.data()['fullName'],
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    reload();
  }

  @override
  Widget build(BuildContext context) {
    return Loader<_Data>(
      load: _load,
      builder: (context, data, reload) {
        // Only teachers who have a login can enter marks.
        final teachers = data.staff
            .where((s) =>
        s.data()['userId'] != null &&
            ['teacher', 'classTeacher'].contains(s.data()['role']))
            .toList();
        Doc? selected;
        for (final c in data.classes) {
          if (c.id == _classId) selected = c;
        }
        final subjects = selected == null
            ? <Map<String, dynamic>>[]
            : subjectsForLevel(data.plan, selected.data()['levelId']);
        final byId = {for (final a in data.allocations) a.id: a.data()};
        final assigned = selected == null
            ? 0
            : subjects
            .where((s) => byId.containsKey(
            allocationId(selected!.id, '${s['id']}')))
            .length;

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_saving) const LinearProgressIndicator(),
            pageTitle(context, 'Teaching Allocation'),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: pickOne(
                'Class',
                _classId,
                {for (final c in data.classes) c.id: '${c.data()['name']}'},
                    (v) => setState(() => _classId = v),
                width: 320,
              ),
            ),
            const SizedBox(height: 16),
            if (data.classes.isEmpty)
              const Text('Create classes on Classes & Homerooms first.'),
            if (teachers.isEmpty)
              const Text('Add teachers with logins on the Staff page first.'),
            if (selected != null && subjects.isEmpty)
              const Text('No subjects for this class. Check its year level '
                  'and add subjects on the Curriculum page.'),
            if (subjects.isNotEmpty)
              Text('$assigned of ${subjects.length} subjects assigned'),
            for (final subject in subjects)
              _row(selected!, subject,
                  byId[allocationId(selected.id, '${subject['id']}')],
                  teachers, reload),
          ],
        );
      },
    );
  }

  Widget _row(
      Doc schoolClass,
      Map<String, dynamic> subject,
      Map<String, dynamic>? current,
      List<Doc> teachers,
      VoidCallback reload,
      ) {
    const none = 'none';
    return Card(
      key: ValueKey('${schoolClass.id}-${subject['id']}-'
          '${current?['teacherStaffId']}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 16,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${subject['name']}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            pickOne(
              'Teacher',
              '${current?['teacherStaffId'] ?? none}',
              {
                none: 'Not assigned',
                for (final t in teachers) t.id: '${t.data()['fullName']}',
              },
              _saving
                  ? null
                  : (v) {
                Doc? teacher;
                for (final t in teachers) {
                  if (t.id == v) teacher = t;
                }
                _assign(schoolClass, subject, teacher, reload);
              },
              width: 300,
            ),
          ],
        ),
      ),
    );
  }
}