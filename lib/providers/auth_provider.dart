import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models/app_models.dart' as models; // Import the User model

enum AuthStatus { unauthenticated, authenticating, authenticated, error }

class AuthProvider with ChangeNotifier {
  AuthStatus _status = AuthStatus.unauthenticated;
  List<models.User> _users = [];
  models.User? _currentUser;
  String? _errorMessage;
  late Future<void> _ready;

  AuthStatus get status => _status;
  bool get isLoggedIn => _status == AuthStatus.authenticated;
  models.User? get currentUser => _currentUser;
  String? get errorMessage => _errorMessage;
  Future<void> get ready => _ready;

  AuthProvider() {
    _ready = loadAuthData();
  }

  Future<void> loadAuthData() async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList('users') ?? [];
    _users = usersJson.map((json) => models.User.fromJson(jsonDecode(json))).toList();

    // If no users exist, create a default admin user
    if (_users.isEmpty) {
      final defaultAdmin = models.User(
        id: 'admin_id',
        username: 'admin',
        password: '123456',
        email: 'admin@example.com',
        phoneNumber: '1234567890',
      );
      _users.add(defaultAdmin);
      await _saveUsers(); // Save the default admin user
    }

    final currentUserId = prefs.getString('currentUserId');
    if (currentUserId != null) {
      _currentUser = _users.firstWhere((user) => user.id == currentUserId, orElse: () => _users.first);
      _status = AuthStatus.authenticated;
    } else {
      _status = AuthStatus.unauthenticated;
    }

    notifyListeners();
  }

  Future<bool> login(String username, String password) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    await Future.delayed(const Duration(seconds: 1)); // Simulate network request

    models.User? user;
    try {
      user = _users.firstWhere(
        (u) => u.username == username && u.password == password,
      );
    } catch (e) {
      user = null;
    }

    if (user != null) {
      _currentUser = user;
      _status = AuthStatus.authenticated;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('currentUserId', user.id);
      notifyListeners();
      return true;
    } else {
      _status = AuthStatus.unauthenticated;
      _errorMessage = "اسم المستخدم أو كلمة المرور غير صحيحة";
      notifyListeners();
      return false;
    }
  }

  Future<bool> register(String username, String password, String email, String phoneNumber) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    await Future.delayed(const Duration(seconds: 1)); // Simulate network request

    // Check if username or email already exists
    if (_users.any((user) => user.username == username)) {
      _errorMessage = "اسم المستخدم موجود بالفعل";
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }
    if (_users.any((user) => user.email == email)) {
      _errorMessage = "البريد الإلكتروني موجود بالفعل";
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }

    final newUser = models.User(
      id: DateTime.now().millisecondsSinceEpoch.toString(), // Simple unique ID
      username: username,
      password: password,
      email: email,
      phoneNumber: phoneNumber,
    );

    _users.add(newUser);
    await _saveUsers();

    // Automatically log in the new user
    return await login(username, password);
  }

  Future<void> logout() async {
    _status = AuthStatus.unauthenticated;
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('currentUserId'); // Remove current user ID
    notifyListeners();
  }

  Future<void> _saveUsers() async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = _users.map((user) => jsonEncode(user.toJson())).toList();
    await prefs.setStringList('users', usersJson);
  }

  Future<bool> updateCredentials(String newUsername, String newPassword) async {
    if (_currentUser == null) {
      _errorMessage = "لا يوجد مستخدم مسجل دخول";
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }

    // التحقق من أن اسم المستخدم الجديد غير مستخدم من قبل مستخدم آخر
    if (newUsername != _currentUser!.username && _users.any((user) => user.username == newUsername && user.id != _currentUser!.id)) {
      _errorMessage = "اسم المستخدم موجود بالفعل";
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }

    // تحديث البيانات
    _currentUser = models.User(
      id: _currentUser!.id,
      username: newUsername,
      password: newPassword,
      email: _currentUser!.email,
      phoneNumber: _currentUser!.phoneNumber,
    );

    // تحديث القائمة
    final index = _users.indexWhere((user) => user.id == _currentUser!.id);
    if (index != -1) {
      _users[index] = _currentUser!;
    }

    // حفظ البيانات
    await _saveUsers();

    _errorMessage = null;
    notifyListeners();
    return true;
  }
}
