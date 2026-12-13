import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../services/local_ai_service.dart';

/// Shown at the top of AI screens. Invisible when the model is installed
/// or ready; otherwise tells the student what's wrong and links to setup.
class AiStatusBanner extends StatelessWidget {
  const AiStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AiModelStatus>(
      valueListenable: LocalAiService.status,
      builder: (context, status, _) {
        if (status != AiModelStatus.missing &&
            status != AiModelStatus.error) {
          return const SizedBox.shrink();
        }

        final missing = status == AiModelStatus.missing;

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.orange),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  missing
                      ? 'The AI model is not set up on this phone yet.'
                      : 'The AI model could not be loaded.',
                ),
              ),
              TextButton(
                onPressed: () => context.push('/ai-setup'),
                child: Text(missing ? 'Set up' : 'Fix'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Progress text that says "Loading the AI model..." while the model is
/// being loaded into memory, and [busyText] the rest of the time.
class AiBusyText extends StatelessWidget {
  final String busyText;
  final TextStyle? style;
  final TextAlign? textAlign;

  const AiBusyText(this.busyText, {super.key, this.style, this.textAlign});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AiModelStatus>(
      valueListenable: LocalAiService.status,
      builder: (context, status, _) {
        return Text(
          status == AiModelStatus.loading
              ? 'Loading the AI model (first use can take up to a minute)...'
              : busyText,
          style: style,
          textAlign: textAlign,
        );
      },
    );
  }
}

/// Turns an AI error into a short message for students.
String friendlyAiError(Object error) {
  if (error is AiModelMissingException) {
    return 'The AI model is not set up yet. Use "Set up" above to install it.';
  }

  if (error is AiCancelledException) {
    return 'Request cancelled.';
  }

  final text = error.toString().replaceFirst('Exception: ', '');

  if (error is StateError || text.contains('Already generating')) {
    return 'The AI is busy. Please try again in a moment.';
  }

  return text;
}
