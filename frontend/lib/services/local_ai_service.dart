import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:llama_flutter_android/llama_flutter_android.dart';
import 'package:path_provider/path_provider.dart';

/// Where the on-device model currently stands. Screens listen to
/// [LocalAiService.status] to decide whether to offer AI features, show a
/// "set up AI" prompt, or tell the student the model is still loading.
enum AiModelStatus {
  /// Haven't looked on disk yet.
  unknown,

  /// No model file in app storage: the student must import one.
  missing,

  /// A model file is installed but not loaded into memory yet.
  installed,

  /// The model is being loaded into memory (can take several seconds).
  loading,

  /// Loaded and ready to answer.
  ready,

  /// Loading failed; see [LocalAiService.lastError].
  error,
}

/// Thrown when an AI feature is used before a model has been imported.
class AiModelMissingException implements Exception {
  @override
  String toString() =>
      'The AI model is not set up on this phone yet. '
      'Open "AI model setup" to import it.';
}

/// Thrown when a request was cancelled (e.g. the student left the screen).
/// Thrown when the phone doesn't have enough free memory to load the model.
class AiLowMemoryException implements Exception {
  @override
  String toString() =>
      'Your phone does not have enough free memory for the AI right now. '
      'Close other apps and try again. Lessons and quizzes still work '
      'without the AI.';
}

class AiCancelledException implements Exception {
  @override
  String toString() => 'The AI request was cancelled.';
}

/// Lets a screen cancel the AI requests it started, without affecting
/// requests from other screens. Call [cancel] from the screen's dispose().
class AiCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) {
      return;
    }

    _cancelled = true;
    LocalAiService._onTokenCancelled(this);
  }
}

class LocalAiService {
  // Not final: after an unload we create a fresh controller, because
  // LlamaController.dispose() permanently closes its internal streams.
  static LlamaController _controller = LlamaController();

  static const String _modelFileName = 'Qwen3.5-0.8B-Q4_K_M.gguf';

  /// Every GGUF file starts with these 4 bytes.
  static const List<int> _ggufMagic = [0x47, 0x47, 0x55, 0x46]; // "GGUF"

  static bool _loaded = false;
  static String? _loadedModelPath;

  /// Current model state, for the UI.
  static final ValueNotifier<AiModelStatus> status = ValueNotifier(
    AiModelStatus.unknown,
  );

  /// Human-readable reason for [AiModelStatus.error].
  static String? lastError;

  /// The single model can only run one generation at a time, and the
  /// plugin throws "Already generating" if asked to start a second. Every
  /// model operation goes through this queue so they run one after another.
  static Future<void> _queue = Future.value();

  /// Token of the generation currently running, so cancelling it can stop
  /// the native generation.
  static AiCancelToken? _activeToken;

  static Future<T> _runExclusive<T>(Future<T> Function() task) {
    final result = _queue.then((_) => task());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  static void _onTokenCancelled(AiCancelToken token) {
    if (identical(token, _activeToken)) {
      debugPrint('Cancelling active generation.');
      // The plugin answers a stop with onDone, which closes the token
      // stream; generateComplete() waits for that before releasing the
      // queue, so the next request can't be hit by a late onDone.
      unawaited(_controller.stop());
    }
  }

  static void _throwIfCancelled(AiCancelToken? token) {
    if (token != null && token.isCancelled) {
      throw AiCancelledException();
    }
  }

  static Future<String> getModelPath() async {
    final directory = await getApplicationSupportDirectory();

    return '${directory.path}/models/$_modelFileName';
  }

  static Future<bool> isModelInstalled() async {
    return File(await getModelPath()).exists();
  }

  /// Checks the disk and updates [status]. Cheap; call at startup and
  /// whenever a screen that offers AI opens.
  static Future<AiModelStatus> refreshStatus() async {
    if (_loaded) {
      status.value = AiModelStatus.ready;
      return status.value;
    }

    if (status.value == AiModelStatus.loading) {
      return status.value;
    }

    final installed = await isModelInstalled();

    if (!installed) {
      status.value = AiModelStatus.missing;
    } else if (status.value != AiModelStatus.error) {
      status.value = AiModelStatus.installed;
    }

    return status.value;
  }

  /// Lets the student pick a .gguf file and copies it into app storage.
  /// Returns the installed path, or null if the picker was cancelled.
  /// [onProgress] receives 0.0–1.0 while copying.
  static Future<String?> importModel({
    void Function(double progress)? onProgress,
  }) async {
    debugPrint('Opening model picker...');

    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['gguf'],
    );

    if (picked == null) {
      debugPrint('Model selection cancelled.');
      return null;
    }

    debugPrint('Selected model: ${picked.name}');

    // Replacing the file under a loaded model is unsafe: unload first.
    // Runs in the queue so it waits for any generation in progress.
    return _runExclusive(() async {
      await _unloadUnlocked();

      final sourceSize = await picked.length();

      final supportDirectory = await getApplicationSupportDirectory();
      final modelDirectory = Directory('${supportDirectory.path}/models');

      if (!await modelDirectory.exists()) {
        await modelDirectory.create(recursive: true);
      }

      final destinationPath = '${modelDirectory.path}/$_modelFileName';

      // Copy to a temporary name so a failed import never leaves a
      // half-written file where the real model should be.
      final partial = File('$destinationPath.partial');

      if (await partial.exists()) {
        await partial.delete();
      }

      final stopwatch = Stopwatch()..start();
      final sink = partial.openWrite();
      var copied = 0;
      var checkedMagic = false;
      final header = <int>[];

      try {
        await for (final chunk in picked.readAsByteStream()) {
          if (!checkedMagic) {
            header.addAll(chunk.take(4 - header.length));

            if (header.length >= 4) {
              checkedMagic = true;

              if (!listEquals(header, _ggufMagic)) {
                throw Exception(
                  'This file is not a GGUF model. '
                  'Please choose the $_modelFileName file.',
                );
              }
            }
          }

          sink.add(chunk);
          copied += chunk.length;

          if (sourceSize > 0) {
            onProgress?.call(copied / sourceSize);
          }
        }

        await sink.flush();
        await sink.close();

        if (!checkedMagic) {
          throw Exception('The selected file is empty or too small.');
        }

        final copiedSize = await partial.length();

        if (copiedSize != sourceSize) {
          throw Exception(
            'Model copy incomplete. '
            'Expected $sourceSize bytes but copied $copiedSize bytes.',
          );
        }

        final destination = File(destinationPath);

        if (await destination.exists()) {
          await destination.delete();
        }

        await partial.rename(destinationPath);
      } catch (_) {
        try {
          await sink.close();
        } catch (_) {}

        if (await partial.exists()) {
          await partial.delete();
        }

        rethrow;
      }

      stopwatch.stop();

      debugPrint(
        'MODEL IMPORT COMPLETE IN: '
        '${(stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(2)} s, '
        '${(copied / (1024 * 1024)).toStringAsFixed(2)} MB',
      );

      lastError = null;
      status.value = AiModelStatus.installed;

      return destinationPath;
    });
  }

  /// Logs whether the model file exists. Never throws.
  static Future<void> checkModel() async {
    final modelPath = await getModelPath();
    final file = File(modelPath);

    if (!await file.exists()) {
      debugPrint('MODEL NOT INSTALLED: $modelPath');
    } else {
      final mb = (await file.length()) / (1024 * 1024);
      debugPrint('MODEL SIZE: ${mb.toStringAsFixed(2)} MB at $modelPath');
    }

    await refreshStatus();
  }

  /// Memory needed on top of the model file (context, buffers) plus a
  /// safety margin so the rest of the phone keeps working.
  static const int _extraMemoryMb = 250;

  /// "MemAvailable" from /proc/meminfo, in MB, or null if unreadable
  /// (e.g. not on Android/Linux).
  static Future<int?> _availableMemoryMb() async {
    try {
      final lines = await File('/proc/meminfo').readAsLines();

      for (final line in lines) {
        if (line.startsWith('MemAvailable:')) {
          final kb = int.tryParse(line.split(RegExp(r'\s+'))[1]);
          return kb == null ? null : kb ~/ 1024;
        }
      }
    } catch (_) {}

    return null;
  }

  /// Phones have a few fast cores and several slow ones; using every core
  /// makes generation slower and the UI laggy. Up to 4 threads, and always
  /// leave at least one core free on small phones.
  static int _threadCount() {
    final cores = Platform.numberOfProcessors;
    if (cores >= 6) return 4;
    return (cores - 1).clamp(1, 4);
  }

  /// Loads the model into memory if needed. Safe to call repeatedly.
  static Future<void> initialize() => _runExclusive(_ensureLoadedUnlocked);

  /// Must only be called from inside [_runExclusive].
  static Future<void> _ensureLoadedUnlocked() async {
    if (_loaded) {
      return;
    }

    final modelPath = await getModelPath();
    final file = File(modelPath);

    if (!await file.exists()) {
      status.value = AiModelStatus.missing;
      throw AiModelMissingException();
    }

    final mb = (await file.length()) / (1024 * 1024);

    // Loading needs roughly the model size plus working memory. On a
    // phone that's already short of RAM, Android would kill the app
    // mid-load, so refuse with a clear message instead.
    final availableMb = await _availableMemoryMb();

    if (availableMb != null && availableMb < mb + _extraMemoryMb) {
      debugPrint('NOT ENOUGH MEMORY: $availableMb MB available');
      throw AiLowMemoryException();
    }

    final threads = _threadCount();

    debugPrint('=============== LOCAL AI INIT ==================');
    debugPrint('Loading model: $modelPath (${mb.toStringAsFixed(2)} MB)');
    debugPrint('Available memory: ${availableMb ?? 'unknown'} MB');
    debugPrint('Threads: $threads, Context size: 1024, GPU layers: 0');

    status.value = AiModelStatus.loading;

    final stopwatch = Stopwatch()..start();

    try {
      await _controller.loadModel(
        modelPath: modelPath,
        threads: threads,
        contextSize: 1024,
        gpuLayers: 0,
      );
    } catch (error, stackTrace) {
      debugPrint('MODEL LOAD FAILED: $error');
      debugPrintStack(stackTrace: stackTrace);

      lastError =
          'The AI model could not be loaded. The file may be damaged, or '
          'the phone may not have enough free memory. Try importing the '
          'model again.';
      status.value = AiModelStatus.error;

      rethrow;
    }

    stopwatch.stop();

    _loaded = true;
    _loadedModelPath = modelPath;
    lastError = null;
    status.value = AiModelStatus.ready;

    debugPrint(
      'MODEL LOADED IN: '
      '${(stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(2)} seconds',
    );
  }

  static Future<String> generateComplete(
    String question, {
    int maxTokens = 100,
    AiCancelToken? cancelToken,
    void Function(String partialAnswer)? onPartial,
  }) {
    return _runExclusive(() async {
      _throwIfCancelled(cancelToken);

      await _ensureLoadedUnlocked();

      _throwIfCancelled(cancelToken);

      await _controller.clearContext();

      final prompt =
          '''
<|im_start|>system
You are EduEdge, a concise CBSE Class 9 and 10 tutor.
Answer accurately using only the information provided by the user.
Use simple language suitable for a school student.
Give only the final answer.
Do not explain your reasoning.
Do not output thinking steps.
<|im_end|>
<|im_start|>user
$question
<|im_end|>
<|im_start|>assistant
<think>

</think>

''';

      debugPrint('=============== GENERATION =====================');
      debugPrint('Model: $_loadedModelPath');
      debugPrint('Max output tokens: $maxTokens');

      final stopwatch = Stopwatch()..start();
      final buffer = StringBuffer();

      _activeToken = cancelToken;

      try {
        final tokens = _controller
            .generate(
              prompt: prompt,
              maxTokens: maxTokens,
              temperature: 0.3,
              topP: 0.9,
              topK: 20,
              minP: 0.0,
              presencePenalty: 0.0,
              // 1.05 let the model loop on the same line ("(1) (2) (3)").
              repeatPenalty: 1.1,
            )
            // Guard against a stuck native generation blocking the queue
            // forever.
            .timeout(
              const Duration(seconds: 90),
              onTimeout: (sink) {
                unawaited(_controller.stop());
                sink.addError(
                  TimeoutException('The AI took too long to respond.'),
                );
                sink.close();
              },
            );

        // Keep reading even after a cancel: the stream ends when the
        // plugin's onDone arrives, which keeps the plugin state clean.
        await for (final token in tokens) {
          if (cancelToken?.isCancelled != true) {
            buffer.write(token);

            // Lets the UI show the answer word by word. The same cleanup
            // as the final answer is applied, so text doesn't jump when
            // generation finishes.
            if (onPartial != null) {
              final partial = _cleanGeneratedAnswer(buffer.toString());

              if (partial.isNotEmpty) {
                onPartial(partial);
              }
            }
          }
        }
      } finally {
        _activeToken = null;
      }

      stopwatch.stop();

      _throwIfCancelled(cancelToken);

      final answer = _cleanGeneratedAnswer(buffer.toString().trim());

      debugPrint('ANSWER:');
      debugPrint(answer);
      debugPrint(
        'GENERATION COMPLETED IN: '
        '${(stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(2)} seconds',
      );

      if (answer.isEmpty) {
        throw Exception('The local AI did not produce a final answer.');
      }

      return answer;
    });
  }

  /// Frees the model from memory. Must only run inside [_runExclusive].
  static Future<void> _unloadUnlocked() async {
    if (!_loaded) {
      return;
    }

    await _controller.dispose();
    _controller = LlamaController();

    _loaded = false;
    _loadedModelPath = null;
    status.value = AiModelStatus.installed;

    debugPrint('Local AI model unloaded.');
  }

  /// Unloads the model after any running request finishes.
  static Future<void> dispose() => _runExclusive(_unloadUnlocked);

  static String _cleanGeneratedAnswer(String answer) {
    var cleaned = answer
        .replaceAll(
          RegExp(r'<think>.*?</think>', dotAll: true, caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'<think>.*$', dotAll: true, caseSensitive: false),
          '',
        )
        .trim();

    cleaned = cleaned
        .replaceAll('**', '')
        .replaceAll(r'\neq', '≠')
        .replaceAll(r'\pm', '±')
        .replaceAll(r'\times', '×');

    cleaned = cleaned.replaceAllMapped(
      RegExp(r'\\sqrt\{([^{}]+)\}'),
      (match) => '√(${match.group(1)})',
    );

    cleaned = cleaned.replaceAllMapped(
      RegExp(r'\\frac\{([^{}]+)\}\{([^{}]+)\}'),
      (match) => '(${match.group(1)})/(${match.group(2)})',
    );

    cleaned = cleaned
        .replaceAll('^2', '²')
        .replaceAll('^3', '³')
        .replaceAll(r'\(', '')
        .replaceAll(r'\)', '')
        .replaceAll(r'\[', '')
        .replaceAll(r'\]', '')
        .replaceAll('\$', '')
        .trim();

    return cleaned;
  }

  static Future<String> summarizeLesson(
    String lessonText, {
    AiCancelToken? cancelToken,
  }) async {
    var content = lessonText.trim();

    if (content.length > 1600) {
      content = content.substring(0, 1600);

      final lastSpace = content.lastIndexOf(' ');

      if (lastSpace > 1200) {
        content = content.substring(0, lastSpace);
      }
    }

    final prompt =
        '''
Create a short summary of the CBSE lesson below.

Rules:
- Return exactly 4 bullet points.
- Each bullet must be one short sentence.
- Use only facts explicitly stated in the lesson.
- Do not infer, invent, or add information.
- Use simple Class 9 or 10 language.
- Include only the most important concepts.
- Give only the four bullet points.
- Use plain text.
- Do not use Markdown bold.
- Do not use LaTeX.
- Do not use dollar signs or backslashes.
- Write mathematics using normal symbols such as x², ±, √ and ≠.

LESSON:
$content
''';

    return generateComplete(prompt, maxTokens: 90, cancelToken: cancelToken);
  }

  static const Set<String> _stopWords = {
    'the', 'and', 'are', 'was', 'were', 'for', 'with', 'that', 'this',
    'what', 'which', 'who', 'whom', 'how', 'why', 'when', 'where', 'does',
    'did', 'has', 'have', 'had', 'its', 'can', 'could', 'will', 'would',
    'should', 'from', 'into', 'about', 'than', 'then', 'there', 'their',
    'them', 'they', 'these', 'those', 'such', 'also', 'only', 'very',
    'some', 'any', 'all', 'not', 'but', 'you', 'your', 'our', 'his', 'her',
    'explain', 'tell', 'give', 'define', 'describe', 'meant', 'mean',
    'means', 'example', 'examples', 'simple', 'simply', 'please', 'points',
    'point', 'important', 'concept', 'lesson', 'chapter', 'between',
    'difference',
  };

  static List<String> _keywords(String text) {
    return RegExp(r'[a-z0-9²³]+')
        .allMatches(text.toLowerCase())
        .map((m) => m.group(0)!)
        .where((w) => w.length >= 3 && !_stopWords.contains(w))
        .toList();
  }

  /// True for "root"/"roots", "discriminant"/"discriminants" and so on,
  /// without needing a real stemmer.
  static bool _wordsMatch(String a, String b) {
    if (a == b) return true;
    if (a.length < 4 || b.length < 4) return false;
    return a.startsWith(b) || b.startsWith(a);
  }

  /// Picks the parts of a lesson that are most relevant to [question], so
  /// the model reads the right section of a long chapter instead of just
  /// its beginning. Lessons that already fit in [maxChars] are returned
  /// whole.
  ///
  /// Works by splitting the lesson into small groups of sentences and
  /// scoring each group by how many (rare) question words it contains. If
  /// nothing matches -- e.g. the question is in Hindi or Marathi and the
  /// lesson is in English -- it falls back to the start of the lesson.
  static String selectRelevantText(
    String lessonText,
    String question, {
    int maxChars = 1000,
  }) {
    final content = lessonText.trim();

    if (content.length <= maxChars) {
      return content;
    }

    // Paragraphs if the lesson has them, otherwise sentences.
    final sentences = content
        .split(RegExp(r'\n\s*\n|(?<=[.!?।])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    // Group sentences into chunks of roughly 250 characters so each chunk
    // carries a complete idea.
    final chunks = <String>[];
    final current = StringBuffer();

    for (final sentence in sentences) {
      if (current.isNotEmpty && current.length + sentence.length > 250) {
        chunks.add(current.toString());
        current.clear();
      }

      if (current.isNotEmpty) current.write(' ');
      current.write(sentence);
    }

    if (current.isNotEmpty) chunks.add(current.toString());

    final questionWords = _keywords(question).toSet();
    final chunkWords = chunks.map(_keywords).toList();

    // Words that appear in fewer chunks are more informative.
    final scores = List<double>.filled(chunks.length, 0);

    for (final qWord in questionWords) {
      final hits = <int>[];

      for (var i = 0; i < chunks.length; i++) {
        if (chunkWords[i].any((w) => _wordsMatch(w, qWord))) {
          hits.add(i);
        }
      }

      if (hits.isEmpty) continue;

      final weight = 1 + (chunks.length / hits.length);

      for (final i in hits) {
        scores[i] += weight;
      }
    }

    final bestFirst = List<int>.generate(chunks.length, (i) => i)
      ..sort((a, b) {
        final byScore = scores[b].compareTo(scores[a]);
        return byScore != 0 ? byScore : a.compareTo(b);
      });

    final chosen = <int>{};
    var used = 0;

    void tryAdd(int i) {
      if (chosen.contains(i)) return;
      final cost = chunks[i].length + 1;
      if (used + cost > maxChars) return;
      chosen.add(i);
      used += cost;
    }

    if (scores.every((s) => s == 0)) {
      // No overlap at all: same behaviour as before, start of the lesson.
      for (var i = 0; i < chunks.length; i++) {
        tryAdd(i);
      }
    } else {
      for (final i in bestFirst) {
        if (scores[i] > 0) tryAdd(i);
      }

      // The opening usually defines the topic; include it if there's room.
      tryAdd(0);
    }

    if (chosen.isEmpty) {
      // A single chunk longer than the budget: cut it at a word boundary.
      final cut = chunks[bestFirst.first].substring(0, maxChars);
      final lastSpace = cut.lastIndexOf(' ');
      return lastSpace > maxChars ~/ 2 ? cut.substring(0, lastSpace) : cut;
    }

    // Keep the original lesson order so the text reads naturally.
    final ordered = chosen.toList()..sort();
    return ordered.map((i) => chunks[i]).join('\n');
  }

  static Future<String> answerQuestion({
    required String lessonText,
    required String question,
    String style = 'concise',
    String language = 'auto',
    String? previousQuestion,
    String? previousAnswer,
    AiCancelToken? cancelToken,
    void Function(String partialAnswer)? onPartial,
  }) async {
    // Follow-ups like "explain more" or "repeat that" need the previous
    // turn; without it the model has nothing to refer to and starts
    // echoing its instructions. Use both turns to find lesson text too.
    final content = selectRelevantText(
      lessonText,
      '${previousQuestion ?? ''} $question',
    );

    // A 0.8B model follows the last instruction it reads far more reliably
    // than one in the middle of a list, so the language goes at the very
    // end of the prompt, with the language's own name.
    const nativeNames = {'Hindi': 'Hindi (हिंदी)', 'Marathi': 'Marathi (मराठी)'};
    final languageLine = language == 'auto'
        ? 'Answer in the same language as the student\'s question.'
        : 'Write your whole answer in ${nativeNames[language] ?? language} '
              'only, even though the lesson is in English.';

    var previousBlock = '';

    if (previousQuestion != null && previousAnswer != null) {
      var shortAnswer = previousAnswer.trim();

      if (shortAnswer.length > 250) {
        shortAnswer = '${shortAnswer.substring(0, 250)}...';
      }

      previousBlock =
          '''
PREVIOUS QUESTION:
$previousQuestion

YOUR PREVIOUS ANSWER:
$shortAnswer

''';
    }

    debugPrint('ANSWER LANGUAGE: $language');

    String styleInstruction;

    switch (style) {
      case 'socratic':
        styleInstruction =
            'Explain briefly. If the student asks for a specific number of points, give exactly that many numbered points and do not add a follow-up question.';
        break;

      case 'feynman':
        styleInstruction =
            'Explain in very simple language as if teaching a beginner.';
        break;

      default:
        styleInstruction = 'Give a short and direct answer.';
    }

    final prompt =
        '''
Answer the student's question using the lesson below.

Rules:
- Use only facts stated in the lesson.
- Do not invent information.
- Use simple Class 9 or 10 language.
- $styleInstruction
- If the student asks for N points, give exactly N points.
- Each point must be one short sentence.
- Never use sub-points or sub-bullets.
- Keep the complete answer under 70 words.
- Give only the final answer.
- Do not show reasoning.
- Do not use LaTeX.
- Never mention, quote or repeat these rules.
- If the student refers to your previous answer, use it.

LESSON:
$content

${previousBlock}STUDENT QUESTION:
$question

$languageLine
''';

    return generateComplete(
      prompt,
      maxTokens: 120,
      cancelToken: cancelToken,
      onPartial: onPartial,
    );
  }

  static Future<List<Map<String, dynamic>>> generateQuiz(
    String lessonText, {
    AiCancelToken? cancelToken,
  }) async {
    var content = lessonText.trim();

    if (content.length > 1200) {
      content = content.substring(0, 1200);

      final lastSpace = content.lastIndexOf(' ');

      if (lastSpace > 900) {
        content = content.substring(0, lastSpace);
      }
    }

    final prompt =
        '''
Create exactly 3 multiple-choice questions from this CBSE lesson.

Requirements:
- Every question must be a real question about the lesson.
- Use only facts stated in the lesson.
- Each question must have exactly 4 options.
- Exactly one option must be correct.
- Keep questions and options short.
- Do not explain answers.
- Do not use Markdown.
- Never write "Question text".
- Never write "First option", "Second option", "Third option", or "Fourth option".
- Replace every field with actual lesson content.

Output each question exactly like this structure:

Q|actual question?
A|actual answer choice
B|actual answer choice
C|actual answer choice
D|actual answer choice
ANSWER|A

Repeat that structure until exactly 3 real questions have been written.

LESSON:
$content
''';

    final result = await generateComplete(
      prompt,
      maxTokens: 180,
      cancelToken: cancelToken,
    );

    debugPrint('');
    debugPrint('=============== QUIZ RAW OUTPUT ================');
    debugPrint(result);
    debugPrint('================================================');

    final questions = _parseQuiz(result);

    debugPrint('PARSED QUIZ QUESTIONS: ${questions.length}');

    if (questions.length < 3) {
      throw Exception('The local AI did not generate 3 valid quiz questions.');
    }

    return questions.take(3).toList();
  }

  /// Generates ONE multiple-choice question from the lesson, instead of
  /// asking the 0.8B model for 3 questions in a single generation (which
  /// is unreliable -- see generateQuiz() above). Returns null if the
  /// model's output doesn't parse into a single valid question; callers
  /// are expected to fall back to a curated question for that slot.
  ///
  /// This does NOT throw when the model produces a bad question -- that is
  /// an expected, routine outcome with this model size, not an error. It
  /// does rethrow [AiCancelledException] and [AiModelMissingException] so
  /// the caller can stop trying for the remaining slots.
  static Future<Map<String, dynamic>?> generateSingleQuestion(
    String lessonText, {
    List<String> avoidQuestions = const [],
    AiCancelToken? cancelToken,
  }) async {
    var content = lessonText.trim();

    if (content.length > 1200) {
      content = content.substring(0, 1200);

      final lastSpace = content.lastIndexOf(' ');

      if (lastSpace > 900) {
        content = content.substring(0, lastSpace);
      }
    }

    final avoidBlock = avoidQuestions.isEmpty
        ? ''
        : '''

Do not repeat or closely resemble these already-used questions:
${avoidQuestions.map((q) => '- $q').join('\n')}
''';

    final prompt =
        '''
Create exactly 1 multiple-choice question from this CBSE lesson.

Requirements:
- The question must be a real question about the lesson.
- Use only facts stated in the lesson.
- The question must have exactly 4 options.
- Exactly one option must be correct.
- Keep the question and options short.
- Do not explain the answer.
- Do not use Markdown.
- Never write "Question text".
- Never write "First option", "Second option", "Third option", or "Fourth option".
- Replace every field with actual lesson content.
$avoidBlock
Output the question exactly like this structure, and nothing else:

Q|actual question?
A|actual answer choice
B|actual answer choice
C|actual answer choice
D|actual answer choice
ANSWER|A

LESSON:
$content
''';

    String result;

    try {
      result = await generateComplete(
        prompt,
        maxTokens: 90,
        cancelToken: cancelToken,
      );
    } on AiCancelledException {
      rethrow;
    } on AiModelMissingException {
      rethrow;
    } on AiLowMemoryException {
      rethrow;
    } catch (error) {
      debugPrint('SINGLE QUESTION GENERATION FAILED: $error');
      return null;
    }

    debugPrint('');
    debugPrint('=============== SINGLE QUESTION RAW OUTPUT =====');
    debugPrint(result);
    debugPrint('================================================');

    final parsed = _parseQuiz(result);

    if (parsed.isEmpty) {
      return null;
    }

    final question = parsed.first;

    if (!validateQuestion(question)) {
      return null;
    }

    return question;
  }

  /// Academic/structural safety check for one parsed question.
  ///
  /// IMPORTANT: this only proves the question is *structurally* usable
  /// (nonempty, 4 unique options, valid answer index, no placeholder
  /// text left over from the prompt template). It does NOT prove the
  /// question is academically correct -- the model can still produce a
  /// structurally valid question with a wrong answer key or a nonsense
  /// distractor. There is no reliable on-device way to verify academic
  /// correctness for an 0.8B model, which is exactly why curated
  /// fallback questions exist: prefer a fallback over an unverifiable
  /// "successfully parsed" AI question whenever there is any doubt.
  static bool validateQuestion(Map<String, dynamic> question) {
    final text = (question['q'] as String?)?.trim() ?? '';
    final options = (question['options'] as List?)?.cast<String>() ?? [];
    final answer = question['answer'] as int?;

    if (text.isEmpty || text.length < 8) {
      return false;
    }

    final lowerText = text.toLowerCase();
    if (lowerText.contains('question text') ||
        lowerText.contains('actual question')) {
      return false;
    }

    if (options.length != 4) {
      return false;
    }

    final seen = <String>{};
    for (final option in options) {
      final trimmed = option.trim();

      if (trimmed.isEmpty) {
        return false;
      }

      final lower = trimmed.toLowerCase();
      if (lower.contains('first option') ||
          lower.contains('second option') ||
          lower.contains('third option') ||
          lower.contains('fourth option') ||
          lower.contains('actual answer choice')) {
        return false;
      }

      // Reject duplicate options (case-insensitive) -- a quiz where two
      // choices are identical text is never a fair/valid question.
      if (!seen.add(lower)) {
        return false;
      }
    }

    if (answer == null || answer < 0 || answer > 3) {
      return false;
    }

    return true;
  }

  static List<Map<String, dynamic>> _parseQuiz(String text) {
    final questions = <Map<String, dynamic>>[];

    String? currentQuestion;
    final options = <String>[];
    int? currentAnswer;

    void saveQuestion() {
      final question = currentQuestion?.trim() ?? '';

      final lowerQuestion = question.toLowerCase();

      final invalidQuestion =
          question.isEmpty ||
          lowerQuestion == 'question text' ||
          lowerQuestion == 'actual question?' ||
          lowerQuestion.contains('question text');

      final invalidOptions = options.any((option) {
        final value = option.toLowerCase();

        return value.contains('first option') ||
            value.contains('second option') ||
            value.contains('third option') ||
            value.contains('fourth option') ||
            value.contains('actual answer choice');
      });

      if (!invalidQuestion &&
          !invalidOptions &&
          options.length == 4 &&
          currentAnswer != null &&
          currentAnswer! >= 0 &&
          currentAnswer! <= 3) {
        questions.add({
          'q': question,
          'options': List<String>.from(options),
          'answer': currentAnswer,
        });
      }

      currentQuestion = null;
      options.clear();
      currentAnswer = null;
    }

    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty);

    for (final originalLine in lines) {
      var line = originalLine
          .replaceAll('```text', '')
          .replaceAll('```', '')
          .trim();

      line = line.replaceFirst(RegExp(r'^(?:[-*]\s*)?(?:\d+[.)]\s*)?'), '');

      final questionMatch = RegExp(
        r'^(?:Q|QUESTION)(?:\d+)?\s*(?:\||:)\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(line);

      if (questionMatch != null) {
        saveQuestion();

        currentQuestion = questionMatch.group(1)?.trim();

        continue;
      }

      final optionMatch = RegExp(
        r'^([ABCD])\s*(?:\||:)\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(line);

      if (optionMatch != null && currentQuestion != null) {
        final option = optionMatch.group(2)?.trim() ?? '';

        if (option.isNotEmpty && options.length < 4) {
          options.add(option);
        }

        continue;
      }

      final answerMatch = RegExp(
        r'^(?:ANSWER|ANS)\s*(?:\||:)\s*(?:OPTION\s*)?([ABCD])',
        caseSensitive: false,
      ).firstMatch(line);

      if (answerMatch != null && currentQuestion != null) {
        final letter = answerMatch.group(1)!.toUpperCase();

        currentAnswer = const ['A', 'B', 'C', 'D'].indexOf(letter);
      }
    }

    saveQuestion();

    return questions;
  }
}
