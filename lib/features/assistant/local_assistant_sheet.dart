import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/local_assistant_repository.dart';

class LocalAssistantSheet extends StatefulWidget {
  const LocalAssistantSheet({required this.database, super.key});

  final Database database;

  @override
  State<LocalAssistantSheet> createState() => _LocalAssistantSheetState();
}

class _LocalAssistantSheetState extends State<LocalAssistantSheet> {
  late final LocalAssistantRepository _assistant;
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _messages = <_AssistantMessage>[
    const _AssistantMessage(
      text: 'Olá! Estou preparando seus dados locais para ajudar.',
      fromUser: false,
    ),
  ];
  bool _sending = false;

  static const _suggestions = [
    'D8 de amanhã',
    'Pendências de hoje',
    'Vacas prenhes',
    'Protocolos abertos',
    'Vacas vazias',
    'Taxa de prenhez',
    'Estoque baixo',
    'Carência ativa do leite',
    'Listar fazendas',
    'Ajuda',
  ];

  @override
  void initState() {
    super.initState();
    _assistant = LocalAssistantRepository(widget.database);
    _loadGreeting();
  }

  Future<void> _loadGreeting() async {
    try {
      final greeting = await _assistant.greeting();
      if (!mounted) return;
      setState(() {
        _messages[0] = _AssistantMessage(text: greeting, fromUser: false);
      });
    } on DatabaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _messages[0] = _AssistantMessage(
          text: 'Não consegui carregar o perfil local. Erro: $error',
          fromUser: false,
        );
      });
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send([String? suggestion]) async {
    final question = (suggestion ?? _messageController.text).trim();
    if (question.isEmpty || _sending) return;

    setState(() {
      _messages.add(_AssistantMessage(text: question, fromUser: true));
      _messageController.clear();
      _sending = true;
    });
    _scrollToLatest();

    try {
      final response = await _assistant.answer(question);
      if (!mounted) return;
      setState(() {
        _messages.add(_AssistantMessage(text: response, fromUser: false));
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          _AssistantMessage(
            text: 'Não consegui consultar os dados locais. Erro: $error',
            fromUser: false,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToLatest();
      }
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height - bottomInset) * 0.82,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(24),
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Colors.white,
                      child: const Icon(Icons.smart_toy_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Assistente VetPro',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            'Consultas locais · não usa internet',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar assistente',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final suggestion = _suggestions[index];
                    return ActionChip(
                      label: Text(suggestion),
                      onPressed: _sending ? null : () => _send(suggestion),
                    );
                  },
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _messages.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }
                    return _MessageBubble(message: _messages[index]);
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Pergunte sobre seus registros',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(18),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Enviar pergunta',
                        onPressed: _sending ? null : _send,
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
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

class _AssistantMessage {
  const _AssistantMessage({required this.text, required this.fromUser});

  final String text;
  final bool fromUser;
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final _AssistantMessage message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Align(
      alignment:
          message.fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: message.fromUser
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(message.fromUser ? 18 : 4),
              bottomRight: Radius.circular(message.fromUser ? 4 : 18),
            ),
          ),
          child: Text(message.text),
        ),
      ),
    );
  }
}
