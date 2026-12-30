import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MafixAnimationApp());
}

class MafixAnimationApp extends StatelessWidget {
  const MafixAnimationApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF18A999);
    return MaterialApp(
      title: 'MAFIX Animation Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
          surface: const Color(0xFF171B22),
        ),
        scaffoldBackgroundColor: const Color(0xFF101319),
        cardColor: const Color(0xFF1B2029),
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFF202630),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
