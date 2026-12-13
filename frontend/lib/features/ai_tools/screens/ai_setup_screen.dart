import 'package:flutter/material.dart';

import '../../../services/local_ai_service.dart';

/// Lets the student install the on-device AI model from a .gguf file on
/// their phone (e.g. copied over USB or shared from another phone). No
/// internet is used.
class AiSetupScreen extends StatefulWidget {
  const AiSetupScreen({super.key});

  @override
  State<AiSetupScreen> createState() => _AiSetupScreenState();
}

class _AiSetupScreenState extends State<AiSetupScreen> {
  bool _importing = false;
  double? _progress;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    LocalAiService.refreshStatus();
  }

  Future<void> _import() async {
    setState(() {
      _importing = true;
      _progress = null;
      _error = null;
      _message = null;
    });

    try {
      final path = await LocalAiService.importModel(
        onProgress: (value) {
          if (mounted) {
            setState(() => _progress = value);
          }
        },
      );

      if (!mounted) return;

      setState(() {
        _message = path == null
            ? null
            : 'AI model installed. It will load the first time you use an '
                  'AI feature.';
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('AI model setup')),
      body: ValueListenableBuilder<AiModelStatus>(
        valueListenable: LocalAiService.status,
        builder: (context, status, _) {
          final installed =
              status == AiModelStatus.installed ||
              status == AiModelStatus.loading ||
              status == AiModelStatus.ready;

          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Icon(
                installed ? Icons.check_circle : Icons.memory,
                size: 64,
                color: installed ? Colors.green : scheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                _statusTitle(status),
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                'EduEdge runs its AI tutor fully on this phone, without '
                'internet. To do that it needs the AI model file '
                '(Qwen3.5-0.8B-Q4_K_M.gguf, about 500 MB).\n\n'
                'Copy the file onto this phone (for example into Downloads), '
                'then tap the button below and choose it. EduEdge keeps its '
                'own copy, so you can delete the original afterwards.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade700, height: 1.4),
              ),
              if (status == AiModelStatus.error &&
                  LocalAiService.lastError != null) ...[
                const SizedBox(height: 16),
                _Notice(
                  text: LocalAiService.lastError!,
                  color: Colors.red,
                ),
              ],
              const SizedBox(height: 32),
              if (_importing) ...[
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 8),
                Text(
                  _progress == null
                      ? 'Waiting for the file...'
                      : 'Copying model... ${(_progress! * 100).toStringAsFixed(0)}%',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Keep EduEdge open until this finishes.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
              ] else
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: _import,
                    icon: const Icon(Icons.folder_open),
                    label: Text(
                      installed ? 'Replace model file' : 'Choose model file',
                    ),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                _Notice(text: _error!, color: Colors.red),
              ],
              if (_message != null) ...[
                const SizedBox(height: 16),
                _Notice(text: _message!, color: Colors.green),
              ],
            ],
          );
        },
      ),
    );
  }

  String _statusTitle(AiModelStatus status) {
    switch (status) {
      case AiModelStatus.unknown:
        return 'Checking AI model...';
      case AiModelStatus.missing:
        return 'AI model not installed';
      case AiModelStatus.installed:
        return 'AI model installed';
      case AiModelStatus.loading:
        return 'Loading AI model...';
      case AiModelStatus.ready:
        return 'AI model ready';
      case AiModelStatus.error:
        return 'AI model could not load';
    }
  }
}

class _Notice extends StatelessWidget {
  final String text;
  final Color color;

  const _Notice({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(text, textAlign: TextAlign.center),
    );
  }
}
