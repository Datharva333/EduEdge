import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lesson/models/lesson.dart';
import '../../lesson/providers/lesson_provider.dart';
import '../../../services/local_ai_service.dart';
import '../../../services/local_storage_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _selectedSubject = 'All';

  /// Saved quiz results per lesson id, shown on the lesson cards.
  Map<String, Map<String, dynamic>> _progress = {};

  @override
  void initState() {
    super.initState();

    _checkLocalModel();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await context.read<LessonProvider>().loadLessons();
      await _loadProgress();
    });
  }

  /// Re-read after returning from any screen, since a quiz may have been
  /// finished there.
  Future<void> _loadProgress() async {
    final ids = context.read<LessonProvider>().lessons.map((l) => l.id);
    final progress = await LocalStorageService.getAllProgress(ids.toList());
    if (mounted) setState(() => _progress = progress);
  }

  void _showThemePicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        // Watching here makes the check mark move as soon as a theme is
        // tapped; the whole app recolors behind the sheet at the same time.
        final controller = sheetContext.watch<ThemeController>();

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: AppTheme.options.map((option) {
              final c = option.colors;

              return ListTile(
                leading: option.key == 'system'
                    ? const Icon(Icons.brightness_auto, size: 28)
                    : _ThemeSwatch(colors: c),
                title: Text(option.name),
                trailing: controller.key == option.key
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : null,
                onTap: () => controller.select(option.key),
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Future<void> _open(String location) async {
    await context.push(location);
    await _loadProgress();
  }

  Future<void> _checkLocalModel() async {
    await LocalAiService.checkModel();
  }

  List<Lesson> _filteredLessons(LessonProvider provider) {
    if (_selectedSubject == 'All') return provider.lessons;
    return provider.lessons
        .where((lesson) => lesson.subject == _selectedSubject)
        .toList(growable: false);
  }

  Future<void> _refresh() async {
    await context.read<LessonProvider>().loadLessons(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().userName;
    final lessons = context.watch<LessonProvider>();
    final scheme = Theme.of(context).colorScheme;

    if (_selectedSubject != 'All' &&
        !lessons.subjects.contains(_selectedSubject)) {
      _selectedSubject = 'All';
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Hi, $user 👋'),
        actions: [
          IconButton(
            icon: const Icon(Icons.palette_outlined),
            tooltip: 'Theme',
            onPressed: () => _showThemePicker(context),
          ),
          IconButton(
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => _open('/progress'),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await context.read<AuthProvider>().logout();
              if (context.mounted) context.go('/login');
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _buildBody(context, lessons, scheme),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    LessonProvider provider,
    ColorScheme scheme,
  ) {
    if (provider.loading && !provider.hasLoaded) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 240),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    if (provider.errorMessage != null && provider.lessons.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 100),
          Icon(Icons.cloud_off, size: 48, color: AppColors.of(context).textMuted),
          const SizedBox(height: 16),
          Text(
            'Could not load lessons',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            provider.errorMessage!,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.of(context).textSecondary),
          ),
          const SizedBox(height: 20),
          Center(
            child: FilledButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    final filteredLessons = _filteredLessons(provider);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: _ActionTile(
                icon: Icons.auto_awesome,
                label: 'AI Hub',
                color: scheme.primary,
                onTap: () => _open('/aihub'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ValueListenableBuilder<AiModelStatus>(
                valueListenable: LocalAiService.status,
                builder: (context, status, _) {
                  final ok =
                      status == AiModelStatus.installed ||
                      status == AiModelStatus.loading ||
                      status == AiModelStatus.ready;

                  return _ActionTile(
                    icon: ok ? Icons.memory : Icons.warning_amber_rounded,
                    label: ok ? 'AI ready' : 'Set up AI',
                    color: ok ? Colors.teal : Colors.orange,
                    onTap: () => context.push('/ai-setup'),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'Subjects',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _SubjectChip(
                label: 'All',
                selected: _selectedSubject == 'All',
                onTap: () => setState(() => _selectedSubject = 'All'),
              ),
              ...provider.subjects.map(
                (subject) => _SubjectChip(
                  label: subject,
                  selected: _selectedSubject == subject,
                  onTap: () => setState(() => _selectedSubject = subject),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${filteredLessons.length} Lessons',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.of(context).textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        if (filteredLessons.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(
              'No lessons available for this subject.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.of(context).textSecondary),
            ),
          )
        else
          ...filteredLessons.map((lesson) => _LessonCard(
                lesson: lesson,
                progress: _progress[lesson.id],
                onTap: () => _open('/lesson/${lesson.id}'),
              )),
      ],
    );
  }
}

class _SubjectChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SubjectChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : AppColors.of(context).borderSubtle,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.of(context).onPrimary : AppColors.of(context).textSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LessonCard extends StatelessWidget {
  final Lesson lesson;
  final Map<String, dynamic>? progress;
  final VoidCallback onTap;

  const _LessonCard({
    required this.lesson,
    required this.progress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final best = progress?['bestScore'];
    final total = progress?['total'];
    final done = progress?['completed'] == true;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: CircleAvatar(
          child: Text(lesson.icon, style: const TextStyle(fontSize: 18)),
        ),
        title: Text(
          lesson.title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          done && best != null && total != null
              ? '${lesson.subject} · Quiz best: $best/$total'
              : lesson.subject,
        ),
        trailing: done
            ? const Icon(Icons.check_circle, color: Colors.green)
            : const Icon(Icons.arrow_forward_ios, size: 14),
        onTap: onTap,
      ),
    );
  }
}

/// Small preview of a theme: background with a surface card and the
/// accent color.
class _ThemeSwatch extends StatelessWidget {
  final AppColors colors;

  const _ThemeSwatch({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 32,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(3),
              ),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 3),
              child: Container(width: 8, height: 3, color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 4),
          Container(
            width: 8,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
      ),
    );
  }
}
