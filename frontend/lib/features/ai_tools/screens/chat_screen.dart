import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';
import '../../../services/local_ai_service.dart';
import '../../../services/mock_service.dart';
import '../widgets/ai_status_banner.dart';

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime time;
  final List<String> suggestions;

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.time,
    this.suggestions = const [],
  });
}

class ChatScreen extends StatefulWidget {
  final String lessonId;
  const ChatScreen({super.key, required this.lessonId});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<ChatMessage> _messages = [];
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _loading = false;
  String _style = 'socratic';
  final AiCancelToken _cancelToken = AiCancelToken();

  /// The answer so far while the AI is still writing it.
  String? _streamingText;

  @override
  void initState() {
    super.initState();
    LocalAiService.refreshStatus();
    _addWelcome();
  }

  void _addWelcome() {
    final lesson = MockService.lessons.firstWhere(
      (l) => l['id'] == widget.lessonId,
      orElse: () => MockService.lessons.first,
    );
    _messages.add(
      ChatMessage(
        text:
            'Hello. What concept from "${lesson['title']}" would you like to explore? We can break it down from first principles or develop an intuitive analogy.',
        isUser: false,
        time: DateTime.now(),
        suggestions: [
          'Explain the key concept simply',
          'Give me a real-world example',
          'What are the most important points?',
        ],
      ),
    );
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _ctrl.text).trim();

    if (text.isEmpty || _loading) {
      return;
    }

    final lesson = MockService.lessons.firstWhere(
      (lesson) => lesson['id'] == widget.lessonId,
      orElse: () => MockService.lessons.first,
    );

    final lessonContent = lesson['content']?.toString().trim() ?? '';

    setState(() {
      _messages.add(
        ChatMessage(text: text, isUser: true, time: DateTime.now()),
      );

      _loading = true;
      _ctrl.clear();
    });

    _scrollToBottom();

    try {
      if (lessonContent.isEmpty) {
        throw Exception('This lesson does not have local content yet.');
      }

      final reply = await LocalAiService.answerQuestion(
        lessonText: lessonContent,
        question: text,
        style: _style,
        cancelToken: _cancelToken,
        onPartial: (partial) {
          if (!mounted) return;
          setState(() => _streamingText = partial);
          _scrollToBottom(animate: false);
        },
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _streamingText = null;
        _messages.add(
          ChatMessage(
            text: reply,
            isUser: false,
            time: DateTime.now(),
            suggestions: const [
              'Can you give a simple example?',
              'What is the most important point?',
              'Ask me a question about this',
            ],
          ),
        );

        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _streamingText = null;
        _messages.add(
          ChatMessage(
            text: 'Could not answer: ${friendlyAiError(error)}',
            isUser: false,
            time: DateTime.now(),
          ),
        );

        _loading = false;
      });
    }

    _scrollToBottom();
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;

      if (!animate) {
        // Used while an answer streams in: many small jumps look smoother
        // than overlapping animations.
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
        return;
      }

      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _cancelToken.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lesson = MockService.lessons.firstWhere(
      (l) => l['id'] == widget.lessonId,
      orElse: () => MockService.lessons.first,
    );

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Socratic Tutor'),
            Text(
              lesson['title'],
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: ['socratic', 'feynman', 'concise'].map((s) {
                final selected = _style == s;
                return GestureDetector(
                  onTap: () => setState(() => _style = s),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppTheme.textPrimary
                          : AppTheme.borderSubtle,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      s[0].toUpperCase() + s.substring(1),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: selected ? Colors.white : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: AiStatusBanner(),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              itemCount: _messages.length + (_loading ? 1 : 0),
              itemBuilder: (context, i) {
                if (i == _messages.length) {
                  final partial = _streamingText;

                  if (partial == null) {
                    return _ThinkingBubble();
                  }

                  return _MessageItem(
                    message: ChatMessage(
                      text: partial,
                      isUser: false,
                      time: DateTime.now(),
                    ),
                    onSuggestionTap: _send,
                  );
                }
                final msg = _messages[i];
                return _MessageItem(message: msg, onSuggestionTap: _send);
              },
            ),
          ),
          _InputBar(
            ctrl: _ctrl,
            loading: _loading,
            onSend: () => _send(),
            style: _style,
          ),
        ],
      ),
    );
  }
}

class _MessageItem extends StatelessWidget {
  final ChatMessage message;
  final Function(String) onSuggestionTap;

  const _MessageItem({required this.message, required this.onSuggestionTap});

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isUser ? AppTheme.textPrimary : AppTheme.surface,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(isUser ? 14 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 14),
              ),
              border: isUser ? null : Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.text,
                  style: TextStyle(
                    fontSize: 13,
                    color: isUser ? Colors.white : AppTheme.textPrimary,
                    height: 1.5,
                  ),
                ),
                if (!isUser) ...[
                  const SizedBox(height: 10),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: message.text));
                        },
                        child: const Row(
                          children: [
                            Icon(
                              Icons.copy,
                              size: 12,
                              color: AppTheme.textMuted,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Copy',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      const Text(
                        'AI Tutor',
                        style: TextStyle(
                          fontSize: 10,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (!isUser && message.suggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: message.suggestions
                  .map(
                    (s) => GestureDetector(
                      onTap: () => onSuggestionTap(s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Text(
                          s,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomRight: Radius.circular(14),
            bottomLeft: Radius.circular(4),
          ),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: AppTheme.textPrimary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: AiBusyText(
                'Thinking...',
                style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  final TextEditingController ctrl;
  final bool loading;
  final VoidCallback onSend;
  final String style;

  const _InputBar({
    required this.ctrl,
    required this.loading,
    required this.onSend,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: ctrl,
                  decoration: InputDecoration(
                    hintText: 'Ask in $style style...',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onSubmitted: (_) => onSend(),
                  textInputAction: TextInputAction.send,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: loading ? null : onSend,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: loading
                          ? AppTheme.textMuted
                          : AppTheme.textPrimary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.send,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
