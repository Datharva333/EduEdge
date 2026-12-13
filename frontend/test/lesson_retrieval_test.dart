import 'package:eduedge/services/local_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A long "chapter" whose relevant part is near the end, as in a real
  // NCERT chapter.
  final filler = List.generate(
    20,
    (i) => 'Paragraph $i talks about general background material number $i.',
  ).join(' ');
  const opening = 'Matter may be classified as a pure substance or a mixture.';
  const tyndall =
      'The scattering of light by colloidal particles is called the Tyndall '
      'effect.';
  final chapter = '$opening $filler $tyndall';

  test('short lessons are returned whole', () {
    const lesson = 'A short lesson. It fits easily.';
    expect(LocalAiService.selectRelevantText(lesson, 'anything'), lesson);
  });

  test('finds the relevant part of a long chapter', () {
    final picked = LocalAiService.selectRelevantText(
      chapter,
      'What is the Tyndall effect?',
      maxChars: 300,
    );

    expect(picked, contains('Tyndall effect'));
    expect(picked.length, lessThanOrEqualTo(300));
  });

  test('matches different forms of a word (scatter / scattering)', () {
    final picked = LocalAiService.selectRelevantText(
      chapter,
      'Why do colloids scatter light?',
      maxChars: 300,
    );

    expect(picked, contains('Tyndall'));
  });

  test('keeps the opening when there is room', () {
    final picked = LocalAiService.selectRelevantText(
      chapter,
      'What is the Tyndall effect?',
      maxChars: 400,
    );

    expect(picked, contains(opening));
    expect(picked.indexOf(opening), lessThan(picked.indexOf('Tyndall')));
  });

  test('falls back to the start when nothing matches (e.g. Hindi)', () {
    final picked = LocalAiService.selectRelevantText(
      chapter,
      'टिंडल प्रभाव क्या है?',
      maxChars: 300,
    );

    expect(picked, startsWith(opening));
    expect(picked.length, lessThanOrEqualTo(300));
  });
}
