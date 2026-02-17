import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../widgets/app_logo.dart';
import '../providers/auth_provider.dart';
import 'login_screen.dart';
import 'home_navigation.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _navigateToNext();
  }

  _navigateToNext() async {
    final auth = context.read<AuthProvider>();
    await auth.ready; // Wait for auth data to load
    await Future.delayed(const Duration(seconds: 3));
    if (mounted) {
      Widget nextScreen = auth.isLoggedIn ? const HomeNavigation() : const LoginScreen();

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => nextScreen),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.green[800]!, Colors.black],
          ),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppLogo(size: 200),
            SizedBox(height: 30),
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 20),
            Text(
              "T.A.L. KARGOO",
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
            Text(
              "Loading Logistic System...",
              style: TextStyle(color: Colors.white60, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
