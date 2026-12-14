// UJ Ride app entry point.
// Loads the saved language, connects to Supabase with the settings in config.dart
// and starts the app inside a phone-sized frame (useful when it runs in a web browser).

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_gate.dart';
import 'config.dart';
import 'lang.dart';
import 'style.dart';

// Starts the app: language first, then the Supabase connection, then the UI.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  runApp(const UjRideApp());
}

// Root widget. Rebuilds the whole app when the language changes (English or Arabic).
class UjRideApp extends StatelessWidget {
  const UjRideApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: language,
      builder: (context, code, _) {
        return MaterialApp(
          key: ValueKey<String>(code),
          title: 'UJ Ride',
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          locale: Locale(code),
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          scrollBehavior: const AppScrollBehavior(),
          builder: (context, child) => PhoneFrame(child: child ?? const SizedBox.shrink()),
          home: const AuthGate(),
        );
      },
    );
  }
}

// iOS-like scrolling (bouncing, no scroll bars) on every platform, including mouse drag on the web.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics();
}

// Keeps the app at phone width on wide screens such as a laptop browser.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= 560) return child;
        final media = MediaQuery.of(context);
        final height = constraints.maxHeight;
        return ColoredBox(
          color: const Color(0xFFDCDCE2),
          child: Center(
            child: Container(
              width: 430,
              height: height,
              decoration: const BoxDecoration(
                color: Palette.background,
                boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 40)],
              ),
              child: MediaQuery(
                data: media.copyWith(size: Size(430, height)),
                child: ClipRect(child: child),
              ),
            ),
          ),
        );
      },
    );
  }
}
