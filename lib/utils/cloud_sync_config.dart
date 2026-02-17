class CloudSyncConfig {
  static const bool _enabled =
      bool.fromEnvironment('TAL_SYNC_ENABLED', defaultValue: false);
  static const String _wsUrl =
      String.fromEnvironment('TAL_SYNC_WS_URL', defaultValue: '');
  static const String _projectId =
      String.fromEnvironment('TAL_SYNC_PROJECT_ID', defaultValue: 'talcargo25');
  static const String _userId =
      String.fromEnvironment('TAL_SYNC_USER_ID', defaultValue: 'anonymous');

  static bool get isCloudEnabled => _enabled && _wsUrl.isNotEmpty;
  static String get disabledReason {
    if (!_enabled) {
      return 'TAL_SYNC_ENABLED=false';
    }
    if (_wsUrl.isEmpty) {
      return 'TAL_SYNC_WS_URL is empty';
    }
    return '';
  }
  static String get syncWebSocketUrl => _wsUrl;
  static String get syncProjectId => _projectId;
  static String get syncUserId => _userId;

  static Future<void> initialize() async {
    // Reserved for future setup hooks.
  }

  static dynamic get firestore => null;
  static dynamic get auth => null;
  static dynamic get authOrNull => null;
}
