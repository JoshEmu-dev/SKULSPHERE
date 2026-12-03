import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../curriculum/grading.dart';

typedef Doc = QueryDocumentSnapshot<Map<String, dynamic>>;
DocumentReference<Map<String, dynamic>> orgRef(String organizationId) =>
    FirebaseFirestore.instance.collection('organizations').doc(organizationId);

List<Map<String, dynamic>> subjectsForLevel(
    Map<String, dynamic> plan, Object? levelId) {
  for (final stage in mapsOf(plan['stages'])) {
    if (!mapsOf(stage['levels']).any((l) => l['id'] == levelId)) continue;
    return [
      for (final s in mapsOf(stage['subjects']))
        if (stringsOf(s['levelIds']).isEmpty ||
            stringsOf(s['levelIds']).contains(levelId))
          s,
    ];
  }
  return [];
}

String allocationId(String classId, String subjectId) =>
    '${classId}_$subjectId';

String markId(String studentId, String termId, String assessmentId,
    String subjectId) =>
    '${studentId}_${termId}_${assessmentId}_$subjectId';

String formatNumber(num n) =>
    n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);

String markText(Map<String, dynamic>? mark) {
  if (mark == null) return 'Not entered';
  final grade = '${mark['grade'] ?? ''}';
  final percent = formatNumber((mark['percent'] as num?) ?? 0);
  return grade.isEmpty ? '$percent%' : '$percent% ($grade)';
}

Widget pickOne(String label, String? value, Map<String, String> options,
    ValueChanged<String?>? onChanged,
    {double width = 240}) =>
    SizedBox(
      width: width,
      child: DropdownButtonFormField<String>(
        value: options.containsKey(value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder()),
        items: [
          for (final e in options.entries)
            DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged,
      ),
    );

Widget pageTitle(BuildContext context, String text) => Text(text,
    style: Theme.of(context)
        .textTheme
        .headlineSmall
        ?.copyWith(fontWeight: FontWeight.w800));


Map<String, String> termOptions(Map<String, dynamic> calendar) => {
  for (final t in mapsOf(calendar['terms']))
    '${t['id']}': '${t['year']} · ${t['name']}',
};

Map<String, String> assessmentOptions(Map<String, dynamic> calendar) => {
  for (final a in mapsOf(calendar['assessments']))
    '${a['id']}': '${a['name']}',
};

class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload)
  builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> _future = widget.load();

  void _reload() => setState(() {
    _future = widget.load();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snap.hasError) {
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Could not load: ${snap.error}',
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _reload, child: const Text('Retry')),
          ]),
        );
      }
      return widget.builder(context, snap.data as T, _reload);
    },
  );
}