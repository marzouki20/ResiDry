import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../database/firebase_connection.dart';
import '../../firebase_options.dart';
import '../auth/presentation/auth_screen.dart';
import 'presentation/laundry_page.dart';

/// Runs only Laundry for all four roles, without the team's home screens:
/// `flutter run -t lib/features/laundry/laundry_dev_main.dart`
///
/// Sign in once, then restart this entry point to open your Laundry space.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final user = await FirebaseConnection.auth.authStateChanges().first;
  runApp(
    MaterialApp(
      title: 'ResiDry Laundry',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: user == null ? const AuthScreen() : const LaundryPage(),
    ),
  );
}
