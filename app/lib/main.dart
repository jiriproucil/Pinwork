import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/config.dart';
import 'core/l10n.dart';
import 'data/backend_factory.dart';
import 'data/deadline_reminders.dart';
import 'data/repository.dart';
import 'ui/common.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = Repository(createBackend(), defaultConfig);
  Object? error;
  try {
    await repo.init();
  } catch (e) {
    error = e;
  }
  final app = PinworkApp(repo: repo, startupError: error);
  runApp(error == null ? DeadlineReminderHost(repo: repo, child: app) : app);
}

class PinworkApp extends StatelessWidget {
  final Repository repo;
  final Object? startupError;
  const PinworkApp({super.key, required this.repo, this.startupError});

  static const _seed = Color(0xFF2563EB);

  ThemeData _theme(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: b)
        .copyWith(
          primary: b == Brightness.light ? _seed : const Color(0xFF9EC1FF),
          surface: b == Brightness.light
              ? Colors.white
              : const Color(0xFF151B28),
          primaryContainer: b == Brightness.light
              ? const Color(0xFFEAF2FF)
              : const Color(0xFF203552),
          surfaceContainerLow: b == Brightness.light
              ? const Color(0xFFF5F7FA)
              : const Color(0xFF1C2433),
          outlineVariant: b == Brightness.light
              ? const Color(0xFFDFE4EB)
              : const Color(0xFF344054),
        );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        side: BorderSide.none,
        backgroundColor: scheme.surface,
        selectedColor: scheme.primaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
      ),
      scaffoldBackgroundColor: scheme.surface,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 19),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => RepoScope(
    repo: repo,
    child: ListenableBuilder(
      listenable: repo,
      builder: (context, _) => MaterialApp(
        title: repo.config.appName,
        debugShowCheckedModeBanner: false,
        locale: startupError == null ? Locale(repo.language) : null,
        supportedLocales: const [Locale('cs'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: switch (repo.appearance) {
          'dark' => ThemeMode.dark,
          'system' => ThemeMode.system,
          _ => ThemeMode.light,
        },
        home: startupError == null
            ? const HomePage()
            : Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Builder(
                      builder: (context) => Text(
                        '${tr(context, 'Nepodařilo se otevřít databázi.')}\n$startupError',
                      ),
                    ),
                  ),
                ),
              ),
      ),
    ),
  );
}
