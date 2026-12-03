// Save as: lib/curriculum/grading.dart
// Grading logic and the grading-scale editor. Other pages (marks, report
// cards) can import this file, so every grade is worked out the same way.
import 'package:flutter/material.dart';

List<Map<String, dynamic>> mapsOf(Object? value) => [
  for (final m in (value as List? ?? const []))
    Map<String, dynamic>.from(m as Map),
];

List<String> stringsOf(Object? value) => [
  for (final s in (value as List? ?? const [])) '$s',
];

Map<String, dynamic>? scaleById(
    List<Map<String, dynamic>> scales, Object? id) {
  for (final s in scales) {
    if (s['id'] == id) return s;
  }
  return null;
}

/// Highest minimum score first.
List<Map<String, dynamic>> sortedBands(List<Map<String, dynamic>> bands) =>
    [...bands]..sort((a, b) => (b['min'] as num).compareTo(a['min'] as num));

/// The grade band for a score out of 100, or null if the score is invalid.
/// Scores are NOT rounded: 79.5 does not reach a band starting at 80.
Map<String, dynamic>? gradeFor(List<Map<String, dynamic>> bands, num score) {
  if (!(score >= 0 && score <= 100)) return null;
  for (final band in sortedBands(bands)) {
    if (score >= (band['min'] as num)) return band;
  }
  return null;
}

/// The grade for a score in one subject: uses the subject's own scale,
/// otherwise the stage default. [plan] is the academic/curriculum document.
Map<String, dynamic>? gradeForSubject(
    Map<String, dynamic> plan, String subjectId, num score) {
  for (final stage in mapsOf(plan['stages'])) {
    for (final subject in mapsOf(stage['subjects'])) {
      if (subject['id'] != subjectId) continue;
      final scale = scaleById(
          mapsOf(plan['scales']), subject['scaleId'] ?? stage['scaleId']);
      return scale == null ? null : gradeFor(mapsOf(scale['bands']), score);
    }
  }
  return null;
}

/// e.g. "A: 80 and above  |  B: 70 to below 80  |  F: 0 to below 70"
String describeBands(List<Map<String, dynamic>> bands) {
  final sorted = sortedBands(bands);
  return [
    for (var i = 0; i < sorted.length; i++)
      i == 0
          ? '${sorted[i]['grade']}: ${sorted[i]['min']} and above'
          : '${sorted[i]['grade']}: ${sorted[i]['min']} to below '
          '${sorted[i - 1]['min']}',
  ].join('  |  ');
}

/// Example starting points. The minimum scores are NOT official boundaries;
/// each school sets its own.
Map<String, String> _examples(String curriculum) {
  const letters = 'A,80\nB,70\nC,60\nD,50\nE,0';
  return {
    if (curriculum == 'Cambridge')
      'Letters A* to U':
      'A*,90\nA,80\nB,70\nC,60\nD,50\nE,40\nF,30\nG,20\nU,0',
    if (curriculum == 'International Baccalaureate (IB)')
      'Numbers 7 to 1': '7,85\n6,72\n5,60\n4,48\n3,35\n2,20\n1,0',
    if (curriculum == 'American')
      'Letters A to F': 'A,90\nB,80\nC,70\nD,60\nF,0',
    if (curriculum == 'British')
      'Numbers 9 to U':
      '9,90\n8,80\n7,70\n6,60\n5,50\n4,40\n3,30\n2,20\n1,10\nU,0',
    'Letters A to E': letters,
  };
}

class ScaleDialog extends StatefulWidget {
  const ScaleDialog(
      {super.key, required this.scale, required this.curriculum});

  final Map<String, dynamic>? scale;
  final String curriculum;

  @override
  State<ScaleDialog> createState() => _ScaleDialogState();
}

class _BandRow {
  _BandRow([String grade = '', String min = '', String remark = ''])
      : grade = TextEditingController(text: grade),
        min = TextEditingController(text: min),
        remark = TextEditingController(text: remark);

  final TextEditingController grade, min, remark;

  void dispose() {
    grade.dispose();
    min.dispose();
    remark.dispose();
  }
}

class _ScaleDialogState extends State<ScaleDialog> {
  late final _name =
  TextEditingController(text: '${widget.scale?['name'] ?? ''}');
  final _test = TextEditingController();
  final _rows = <_BandRow>[];
  final _discarded = <_BandRow>[]; // disposed when the dialog closes
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final b in sortedBands(mapsOf(widget.scale?['bands']))) {
      _rows.add(_BandRow(
          '${b['grade']}', '${b['min']}', '${b['remark'] ?? ''}'));
    }
    if (_rows.isEmpty) _rows.add(_BandRow('', '0'));
  }

  @override
  void dispose() {
    _name.dispose();
    _test.dispose();
    for (final r in [..._rows, ..._discarded]) {
      r.dispose();
    }
    super.dispose();
  }

  void _useExample(String lines) => setState(() {
    _discarded.addAll(_rows);
    _rows
      ..clear()
      ..addAll([
        for (final line in lines.split('\n'))
          _BandRow(line.split(',')[0], line.split(',')[1]),
      ]);
  });

  /// Returns the bands, or an error message explaining what to fix.
  (List<Map<String, dynamic>>?, String?) _read() {
    final bands = <Map<String, dynamic>>[];
    final grades = <String>{};
    final mins = <num>{};
    for (final r in _rows) {
      final grade = r.grade.text.trim();
      final min = num.tryParse(r.min.text.trim());
      if (grade.isEmpty || min == null || !(min >= 0 && min <= 100)) {
        return (null, 'Each row needs a grade and a score from 0 to 100.');
      }
      if (!grades.add(grade.toLowerCase())) {
        return (null, 'Each grade must be different.');
      }
      if (!mins.add(min)) {
        return (null, 'Two grades cannot start at the same score.');
      }
      bands.add({'grade': grade, 'min': min, 'remark': r.remark.text.trim()});
    }
    if (!mins.contains(0)) {
      return (null, 'The lowest grade must start at 0.');
    }
    return (sortedBands(bands), null);
  }

  void _save() {
    final (bands, error) = _read();
    final name = _name.text.trim();
    if (name.isEmpty || bands == null) {
      setState(() => _error = error ?? 'Enter a name for this scale.');
      return;
    }
    Navigator.pop<Map<String, dynamic>>(
        context, {'name': name, 'bands': bands});
  }

  String _preview() {
    final score = num.tryParse(_test.text.trim());
    final (bands, error) = _read();
    if (_test.text.trim().isEmpty) return 'Type a score to try your scale.';
    if (bands == null) return error!;
    final band = score == null ? null : gradeFor(bands, score);
    if (band == null) return 'Enter a score from 0 to 100.';
    final remark = '${band['remark'] ?? ''}';
    return 'Grade ${band['grade']}${remark.isEmpty ? '' : ' · $remark'}';
  }

  InputDecoration _decoration(String label) => InputDecoration(
      labelText: label, isDense: true, border: const OutlineInputBorder());

  Widget _input(TextEditingController controller, String label,
      [TextInputType? type]) =>
      TextField(
        controller: controller,
        keyboardType: type,
        onChanged: (_) => setState(() => _error = null),
        decoration: _decoration(label),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.scale == null
          ? 'Create grading scale'
          : 'Edit grading scale'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _input(_name, 'Scale name'),
              if (widget.scale == null) ...[
                const SizedBox(height: 12),
                const Text('Start from an example. These scores are not '
                    'official: change them to your school\'s grading.'),
                Wrap(spacing: 8, children: [
                  for (final e in _examples(widget.curriculum).entries)
                    ActionChip(
                        label: Text(e.key),
                        onPressed: () => _useExample(e.value)),
                ]),
              ],
              const SizedBox(height: 12),
              for (final row in _rows)
                Padding(
                  key: ObjectKey(row),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(flex: 2, child: _input(row.grade, 'Grade')),
                    const SizedBox(width: 6),
                    Expanded(
                        flex: 2,
                        child: _input(
                            row.min,
                            'From score',
                            const TextInputType.numberWithOptions(
                                decimal: true))),
                    const SizedBox(width: 6),
                    Expanded(flex: 3, child: _input(row.remark, 'Remark')),
                    IconButton(
                      tooltip: 'Remove grade',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _rows.length == 1
                          ? null
                          : () => setState(() {
                        _rows.remove(row);
                        _discarded.add(row);
                      }),
                    ),
                  ]),
                ),
              TextButton.icon(
                onPressed: () => setState(() => _rows.add(_BandRow())),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add grade'),
              ),
              const Divider(),
              _input(_test, 'Test a score (out of 100)'),
              const SizedBox(height: 6),
              Text(_preview()),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style:
                    TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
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