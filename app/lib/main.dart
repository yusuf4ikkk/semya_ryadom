// =============================================================================
// main.dart — запуск приложения «Орунбековы»
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';

import 'core/config.dart';
import 'core/store.dart';
import 'core/web_bridge.dart';
import 'state/app_state.dart';
import 'ui/home.dart';
import 'ui/setup_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  configureUrls(); // в браузере: адреса без «#/» — решётка только для кода семьи
  WidgetsFlutterBinding.ensureInitialized();
  // Шифрование на Android — нативное и быстрое (пакет cryptography_flutter подключается сам)
  await Store.init();
  final state = AppState();
  runApp(App(state: state));
  await state.init();
}

/// Ключ «панели сообщений» всего приложения: показывать подсказки на любом экране
final messenger = GlobalKey<ScaffoldMessengerState>();

class App extends StatefulWidget {
  const App({super.key, required this.state});
  final AppState state;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  StreamSubscription<String>? _toasts;

  @override
  void initState() {
    super.initState();
    // Сообщения от логики («неправильный номер», «место добавлено»…) — на любом экране
    _toasts = widget.state.toasts.stream.listen((t) {
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(t), duration: const Duration(seconds: 5)),
        );
    });
  }

  @override
  void dispose() {
    _toasts?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: Builder(
        builder: (context) {
          final s = AppScope.of(context);
          return MaterialApp(
            title: appName,
            debugShowCheckedModeBanner: false,
            scaffoldMessengerKey: messenger,
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            themeMode: s.themeMode,
            home: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: s.inFamily
                  ? const Home(key: ValueKey('home'))
                  : const SetupScreen(key: ValueKey('setup')),
            ),
          );
        },
      ),
    );
  }
}
