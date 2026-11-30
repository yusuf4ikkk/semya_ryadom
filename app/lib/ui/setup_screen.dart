// =============================================================================
// setup_screen.dart — экран входа: имя, номер WhatsApp, создать семью или войти по коду
// =============================================================================

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/util.dart';
import 'theme.dart';
import 'widgets.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _name = TextEditingController(),
      _phone = TextEditingController(),
      _code = TextEditingController();
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.read(context);
    if (_name.text.isEmpty) _name.text = s.myName;
    if (_phone.text.isEmpty) _phone.text = fmtPhone(s.myPhone);
    if (_code.text.isEmpty && s.linkCode != null) {
      _code.text = pretty(s.linkCode!); // пришли по ссылке-приглашению
    }
  }

  Future<void> _go(String? code) async {
    final s = AppScope.read(context);
    final name = _name.text.trim();
    if (name.isEmpty) return _hint('Напишите своё имя — так вас увидит семья.');
    final phone = s.checkPhone(_phone.text);
    if (phone == null) return;
    if (code != null && norm(code).length < 8) {
      return _hint('Код семьи — 12 букв и цифр, например ABCD-EFGH-JKLM.');
    }
    setState(() => _busy = true);
    await s.saveMe(name, phone);
    code == null ? await s.createFamily() : await s.enter(code);
    if (mounted) setState(() => _busy = false);
  }

  void _hint(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      body: Stack(
        children: [
          const Backdrop(),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Glass(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Приветствие на голубом градиенте
                        Container(
                          padding: const EdgeInsets.fromLTRB(20, 34, 20, 26),
                          decoration: BoxDecoration(gradient: p.gradient),
                          child: Column(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(26),
                                child: Image.asset(
                                  'assets/icon.png',
                                  width: 88,
                                  height: 88,
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                appName,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Вся семья на одной карте, свой чат, маршрут к любому из родных и кнопка SOS.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                controller: _name,
                                maxLength: 24,
                                decoration: const InputDecoration(
                                  hintText: 'Ваше имя (например, Мама)',
                                  counterText: '',
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  hintText: 'Номер WhatsApp (необязательно)',
                                ),
                              ),
                              const SizedBox(height: 14),
                              PrimaryButton(
                                label: _busy ? 'Подождите…' : 'Создать семью',
                                onPressed: _busy ? null : () => _go(null),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(child: Divider(color: p.line)),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      child: Text(
                                        'или войти по коду',
                                        style: TextStyle(color: p.mute),
                                      ),
                                    ),
                                    Expanded(child: Divider(color: p.line)),
                                  ],
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _code,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      decoration: const InputDecoration(
                                        hintText: 'Код семьи',
                                      ),
                                      onSubmitted: (v) => _go(v),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 100,
                                    child: SoftButton(
                                      label: 'Войти',
                                      onPressed: _busy
                                          ? null
                                          : () => _go(_code.text),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.lock_outline,
                                    size: 16,
                                    color: p.mute,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Регистрация не нужна. Координаты, сообщения, фото и номер шифруются на телефоне кодом семьи: '
                                      'прочитать их может только тот, кто знает код. Работает вместе с сайтом — одна семья.',
                                      style: TextStyle(
                                        color: p.mute,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
