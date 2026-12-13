import 'dart:io';

import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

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
            : 'AI model installed. You can now delete the original file to '
                  'free up space. The AI loads the first time you use it.';
      });
    } catch (error) {
      if (!mounted) return;

      // errno 28 = ENOSPC: the phone ran out of storage while copying.
      final outOfSpace =
          error is FileSystemException && error.osError?.errorCode == 28;

      setState(() {
        _error = outOfSpace
            ? 'Your phone ran out of storage while copying. Free up about '
                  '1 GB (videos, photos or unused apps) and try again.'
            : error.toString().replaceFirst('Exception: ', '');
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
                'The AI tutor works fully on this phone, without internet. '
                'It needs one file: Qwen3.5-0.8B-Q4_K_M.gguf (about 500 MB). '
                'You only do this once.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.of(context).textSecondary, height: 1.4),
              ),
              const SizedBox(height: 20),
              const _Step(
                number: 1,
                icon: Icons.share,
                title: 'Get the file',
                text:
                    'Ask your teacher or a friend who has it. They can send it '
                    'with Quick Share / Nearby Share, a USB cable from a '
                    'computer, or an SD card. No internet is needed.',
              ),
              const _Step(
                number: 2,
                icon: Icons.sd_storage,
                title: 'Make space',
                text:
                    'You need about 1 GB free while installing. If your phone '
                    'is full, delete some videos or unused apps first.',
              ),
              const _Step(
                number: 3,
                icon: Icons.folder_open,
                title: 'Choose the file',
                text:
                    'Tap the button below and pick the .gguf file, usually in '
                    'Downloads. Keep EduEdge open while it copies.',
              ),
              const _Step(
                number: 4,
                icon: Icons.delete_outline,
                title: 'Free up space',
                text:
                    'After "AI model installed" appears, EduEdge has its own '
                    'copy. Delete the original file to get about 500 MB back, '
                    'unless you want to share it with classmates.',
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
                  style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12),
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

class _Step extends StatelessWidget {
  final int number;
  final IconData icon;
  final String title;
  final String text;

  const _Step({
    required this.number,
    required this.icon,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: scheme.primary.withValues(alpha: 0.08),
            child: Icon(icon, color: scheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$number. $title',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.of(context).textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
