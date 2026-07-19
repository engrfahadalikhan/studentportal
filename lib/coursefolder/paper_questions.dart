import '../assessment/paper_generator_models.dart';

/// JSON (de)serialization for a paper's questions so a Quiz / Assignment /
/// Midterm / Final can be re-opened and edited later, and the same questions
/// flow into both the paper and its solution. Images are not persisted.
List<Map<String, Object?>> questionsToJson(List<PaperQuestionData> qs) => [
  for (final q in qs)
    {
      'number': q.number,
      'text': q.text,
      'marks': q.marks,
      'clo': q.clo,
      'plo': q.plo,
      'time': q.timeMinutes,
      'subparts': [
        for (final s in q.subparts) {'text': s.text, 'marks': s.marks},
      ],
      'options': q.options,
    },
];

List<PaperQuestionData> questionsFromJson(List<dynamic> list) => [
  for (final m in list)
    if (m is Map)
      PaperQuestionData(
        number: (m['number'] ?? '').toString(),
        text: (m['text'] ?? '').toString(),
        marks: (m['marks'] ?? '').toString(),
        clo: (m['clo'] ?? '').toString(),
        plo: (m['plo'] ?? '').toString(),
        timeMinutes: int.tryParse('${m['time'] ?? 0}') ?? 0,
        subparts: [
          for (final s in (m['subparts'] as List? ?? const []))
            if (s is Map)
              PaperSubpartData(
                text: (s['text'] ?? '').toString(),
                marks: (s['marks'] ?? '').toString(),
              ),
        ],
        options: [
          for (final o in (m['options'] as List? ?? const [])) '$o',
        ],
      ),
];

/// True when at least one question actually has text.
bool hasAnyQuestion(List<PaperQuestionData> qs) =>
    qs.any((q) => q.text.trim().isNotEmpty);
