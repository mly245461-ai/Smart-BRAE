
import 'package:flutter/material.dart';
import 'screens/app_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartBRApp());
}

class SmartBRApp extends StatelessWidget {
  const SmartBRApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart-BR',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB83280),
        ),
        scaffoldBackgroundColor: const Color(0xFFFFF7FB),
      ),
      home: const AppShell(),
    );
  }
}
