// =============================================================================
// assistant_screen.dart — помощник: команды («до работы», «где папа»,
// «позвони маме», «напиши семье …»), погода, калькулятор и вопросы
// к бесплатному ИИ без ключа (или к Claude со своим ключом). Голосовой ввод.
// =============================================================================

import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'chats_tab.dart' show openConversation;
import 'theme.dart';
import 'widgets.dart';

const _hints = [
  'До работы',
  'Где папа?',
  'Кто дома?',
  'Какая погода?',
  'У кого садится батарея?',
  'Сколько будет 25×4?',
  'Расскажи анекдот',
  'Что приготовить на ужин?',
];

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send(AppState s, [String? text]) {
    final t = (text ?? _input.text).trim();
    if (t.isEmpty) return;
    _input.clear();
    s.ask(t);
  }

  void _act(AppState s, String action) {
    if (action == 'map') {
      Navigator.of(context).popUntil((r) => r.isFirst);
      s.setTab(0);
    } else if (action.startsWith('member:')) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      s.openMember(action.substring(7));
    } else if (action.startsWith('chat:')) {
      openConversation(context, action.substring(5));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final log = s.assistantLog.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(shape: BoxShape.circle, color: p.acc),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 19,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Помощник',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                Text(
                  s.assistantBusy
                      ? 'думает…'
                      : (s.aiKey.isEmpty
                            ? 'команды и бесплатный ИИ'
                            : 'команды и Claude'),
                  style: TextStyle(
                    fontSize: 13,
                    color: s.assistantBusy ? p.acc : p.mute,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: log.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Narrow(
                        max: 460,
                        child: Column(
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 54,
                              color: p.acc,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Чем помочь?',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Скажите или напишите: «до работы», «где папа», «позвони маме», «напиши семье купи хлеб» — '
                              'или задайте любой вопрос. Ключ не нужен.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.mute),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                for (final h in _hints)
                                  ActionChip(
                                    label: Text(h),
                                    side: BorderSide(
                                      color: p.acc.withValues(alpha: .45),
                                    ),
                                    labelStyle: TextStyle(color: p.acc),
                                    backgroundColor: Colors.transparent,
                                    shape: const StadiumBorder(),
                                    onPressed: () => _send(s, h),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: log.length + (s.assistantBusy ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (s.assistantBusy && i == 0) {
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: p.bubble,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: p.acc,
                              ),
                            ),
                          ),
                        );
                      }
                      final m = log[i - (s.assistantBusy ? 1 : 0)];
                      return Narrow(
                        child: Align(
                          alignment: m.user
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(top: 6),
                            constraints: BoxConstraints(
                              maxWidth:
                                  (MediaQuery.sizeOf(context).width
                                      .clamp(0, 720)) *
                                  .82,
                            ),
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            decoration: BoxDecoration(
                              color: m.user ? p.mine : p.bubble,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SelectableText(
                                  m.text,
                                  style: TextStyle(
                                    color: m.user ? Colors.white : p.ink,
                                    fontSize: 15.5,
                                  ),
                                ),
                                if (m.action != null) ...[
                                  const SizedBox(height: 6),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      backgroundColor: p.soft,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () => _act(s, m.action!),
                                    icon: Icon(
                                      m.action == 'map'
                                          ? Icons.map_outlined
                                          : (m.action!.startsWith('chat:')
                                                ? Icons.chat_outlined
                                                : Icons
                                                      .person_pin_circle_outlined),
                                      size: 18,
                                    ),
                                    label: Text(
                                      m.action == 'map'
                                          ? 'Открыть карту'
                                          : (m.action!.startsWith('chat:')
                                                ? 'Открыть чат'
                                                : 'Показать'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          // Поле ввода внизу
          Container(
            decoration: BoxDecoration(
              color: p.glass,
              border: Border(top: BorderSide(color: p.line, width: .5)),
            ),
            padding: EdgeInsets.fromLTRB(
              10,
              8,
              10,
              8 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Narrow(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(s),
                      decoration: InputDecoration(
                        hintText: 'Например: до работы',
                        isDense: true,
                        filled: true,
                        fillColor:
                            Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1C1C1E)
                            : Colors.white,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(21),
                          borderSide: BorderSide(color: p.line),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(21),
                          borderSide: BorderSide(color: p.acc, width: 1.2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  MicButton(
                    controller: _input,
                    onDone: () => _send(s),
                  ), // договорил — сразу выполняем
                  const SizedBox(width: 6),
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => _send(s),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.acc,
                      ),
                      child: const Icon(
                        Icons.arrow_upward_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
