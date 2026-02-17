import 'package:flutter/material.dart';

class AppLogo extends StatelessWidget {
  final double size;
  final bool showText;
  
  const AppLogo({
    super.key, 
    this.size = 120, 
    this.showText = true
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.green[700]!,
                Colors.green[900]!,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.green.withAlpha(80),
                blurRadius: 20,
                spreadRadius: 2,
                offset: const Offset(0, 10),
              )
            ],
            border: Border.all(color: Colors.white, width: 3),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // خلفية خفيفة
              Icon(Icons.public, size: size * 0.7, color: Colors.white.withAlpha(30)),
              
              // أيقونة الطائرة (مسافرين)
              Positioned(
                top: size * 0.2,
                right: size * 0.2,
                child: Icon(Icons.flight_takeoff, size: size * 0.35, color: Colors.red[600]),
              ),
              
              // أيقونة الشاحنة (توصيل)
              Positioned(
                bottom: size * 0.2,
                left: size * 0.2,
                child: Icon(Icons.local_shipping, size: size * 0.35, color: Colors.white),
              ),
              
              // خطوط الحركة
              Center(
                child: Container(
                  width: size * 0.8,
                  height: 2,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.transparent, Colors.white.withAlpha(150), Colors.transparent],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (showText) ...[
          const SizedBox(height: 15),
          Text(
            "T.A.L. KARGOO",
            style: TextStyle(
              fontSize: size * 0.22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: 1.5,
              shadows: const [
                Shadow(color: Colors.black45, blurRadius: 5, offset: Offset(2, 2))
              ],
            ),
          ),
        ],
      ],
    );
  }
}
