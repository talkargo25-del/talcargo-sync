import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/inventory_provider.dart';
import 'main_app_screen.dart';

class HomeNavigation extends StatefulWidget {
  const HomeNavigation({super.key});
  @override
  State<HomeNavigation> createState() => _HomeNavigationState();
}

class _HomeNavigationState extends State<HomeNavigation> {
  int _selectedIndex = 0;

  final List<Widget> _screens = [
    const MerchantDashboard(),            
    const WarehousePage(isIstanbul: true), 
    const TravelersPage(),                 
    const WarehousePage(isIstanbul: false),
    const SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final pendingSync = context.watch<InventoryProvider>().pendingSyncChanges;
    final pendingLabel = pendingSync > 99 ? '99+' : pendingSync.toString();

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex, 
        children: _screens
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: Colors.green[800],
        unselectedItemColor: Colors.grey,
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
        items: [
          const BottomNavigationBarItem(icon: Icon(Icons.groups), label: 'التجار'),
          const BottomNavigationBarItem(
            icon: Stack(
              alignment: Alignment.center,
              children: [
                Icon(Icons.warehouse),
                Positioned(right: 0, top: 0, child: Text("🇹🇷", style: TextStyle(fontSize: 10))),
              ],
            ), 
            label: 'اسطنبول'
          ),
          const BottomNavigationBarItem(icon: Icon(Icons.flight_takeoff), label: 'المسافرين'),
          const BottomNavigationBarItem(
            icon: Stack(
              alignment: Alignment.center,
              children: [
                Icon(Icons.location_city),
                Positioned(right: 0, top: 0, child: Text("🇩🇿", style: TextStyle(fontSize: 10))),
              ],
            ), 
            label: 'قسنطينة'
          ),
          BottomNavigationBarItem(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.settings),
                if (pendingSync > 0)
                  Positioned(
                    right: -8,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.red[700],
                        borderRadius: BorderRadius.circular(10),
                      ),
                      constraints: const BoxConstraints(minWidth: 18, minHeight: 14),
                      child: Text(
                        pendingLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            label: 'الإعدادات',
          ),
        ],
      ),
    );
  }
}
