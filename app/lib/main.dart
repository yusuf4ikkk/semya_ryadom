// =============================================================================
// main.dart — запуск приложения «Орунбековы»
// =============================================================================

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

class App extends StatelessWidget {
  const App({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: Builder(builder: (context) {
        final s = AppScope.of(context);
        return MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: s.themeMode,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: s.inFamily ? const Home(key: ValueKey('home')) : const SetupScreen(key: ValueKey('setup')),
          ),
        );
      }),
    );
  }
}
