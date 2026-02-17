import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../utils/cloud_sync_config.dart';

typedef RemoteChangeCallback = Future<void> Function(Map<String, dynamic> change);
typedef RemoteStateCallback = Future<void> Function(Map<String, dynamic> state);
typedef ConflictCallback = Future<void> Function(
  String entityKey,
  Map<String, dynamic> localChange,
  Map<String, dynamic> remoteChange,
);
typedef SyncStatusChangedCallback = void Function();

class SyncManager {
  static const String _deviceIdKey = 'sync_device_id';
  static const String _queueKey = 'sync_pending_queue';
  static const String _entityVersionKey = 'sync_entity_versions';
  static const String _lastServerClockKey = 'sync_last_server_clock';

  final Duration reconnectDelay;
  final Duration flushInterval;

  SharedPreferences? _prefs;
  WebSocketChannel? _channel;
  StreamSubscription? _channelSub;
  Timer? _reconnectTimer;
  Timer? _flushTimer;
  bool _disposed = false;
  bool _connected = false;
  bool _initialized = false;
  bool _isFlushing = false;

  String _deviceId = '';
  int _lastServerClock = 0;
  int? _lastSyncedAtMs;
  String? _lastError;
  List<Map<String, dynamic>> _pendingQueue = <Map<String, dynamic>>[];
  Map<String, int> _entityVersions = <String, int>{};

  RemoteChangeCallback? _onRemoteChange;
  RemoteStateCallback? _onRemoteState;
  ConflictCallback? _onConflict;
  SyncStatusChangedCallback? _onStatusChanged;

  SyncManager({
    this.reconnectDelay = const Duration(seconds: 3),
    this.flushInterval = const Duration(seconds: 2),
  });

  Future<void> initialize({
    required RemoteChangeCallback onRemoteChange,
    required RemoteStateCallback onRemoteState,
    ConflictCallback? onConflict,
    SyncStatusChangedCallback? onStatusChanged,
  }) async {
    if (!CloudSyncConfig.isCloudEnabled || _initialized) return;

    _onRemoteChange = onRemoteChange;
    _onRemoteState = onRemoteState;
    _onConflict = onConflict;
    _onStatusChanged = onStatusChanged;
    await _ensureStorageReady();

    _initialized = true;
    _connect();
    _flushTimer = Timer.periodic(flushInterval, (_) => flush());
    _emitStatusChanged();
  }

  Future<void> dispose() async {
    _disposed = true;
    _connected = false;
    _reconnectTimer?.cancel();
    _flushTimer?.cancel();
    await _channelSub?.cancel();
    await _channel?.sink.close();
    _emitStatusChanged();
  }

  bool get isCloudEnabled => CloudSyncConfig.isCloudEnabled;
  bool get isConnected => _connected;
  bool get isSyncing => _isFlushing;
  int get pendingChangesCount => _pendingQueue.length;
  DateTime? get lastSyncedAt =>
      _lastSyncedAtMs == null ? null : DateTime.fromMillisecondsSinceEpoch(_lastSyncedAtMs!);
  String? get lastError => _lastError;

  Future<void> enqueueEntityUpsert({
    required String collection,
    required String id,
    required Map<String, dynamic> payload,
  }) async {
    if (!CloudSyncConfig.isCloudEnabled) return;
    await _ensureStorageReady();
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = '$collection:$id';
    _entityVersions[key] = now;
    await _saveEntityVersions();

    final enrichedPayload = <String, dynamic>{
      ...payload,
      '_sync': <String, dynamic>{
        'entityKey': key,
        'updatedAt': now,
        'deviceId': _deviceId,
      },
    };

    _pendingQueue.add(<String, dynamic>{
      'changeId': _generateChangeId(),
      'type': 'upsert',
      'collection': collection,
      'id': id,
      'payload': enrichedPayload,
      'updatedAt': now,
      'deviceId': _deviceId,
    });
    await _saveQueue();
    _emitStatusChanged();
    unawaited(flush());
  }

  Future<void> enqueueEntityDelete({
    required String collection,
    required String id,
    String? warehouse,
  }) async {
    if (!CloudSyncConfig.isCloudEnabled) return;
    await _ensureStorageReady();
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = '$collection:$id';
    _entityVersions[key] = now;
    await _saveEntityVersions();

    _pendingQueue.add(<String, dynamic>{
      'changeId': _generateChangeId(),
      'type': 'delete',
      'collection': collection,
      'id': id,
      'warehouse': warehouse,
      'updatedAt': now,
      'deviceId': _deviceId,
    });
    await _saveQueue();
    _emitStatusChanged();
    unawaited(flush());
  }

  Future<void> enqueueFullState(Map<String, dynamic> state) async {
    if (!CloudSyncConfig.isCloudEnabled) return;
    await _ensureStorageReady();
    final now = DateTime.now().millisecondsSinceEpoch;
    _pendingQueue.add(<String, dynamic>{
      'changeId': _generateChangeId(),
      'type': 'full_state',
      'state': state,
      'updatedAt': now,
      'deviceId': _deviceId,
    });
    await _saveQueue();
    _emitStatusChanged();
    unawaited(flush());
  }

  Future<void> flush() async {
    if (!_connected || _isFlushing || _pendingQueue.isEmpty) return;
    if (_channel == null) return;

    _isFlushing = true;
    _emitStatusChanged();
    try {
      final payload = <String, dynamic>{
        'type': 'changes',
        'deviceId': _deviceId,
        'lastServerClock': _lastServerClock,
        'changes': _pendingQueue,
      };
      _channel!.sink.add(jsonEncode(payload));
      _lastError = null;
    } catch (_) {
      _connected = false;
      _lastError = 'تعذر إرسال التغييرات إلى خادم المزامنة.';
      _scheduleReconnect();
      _emitStatusChanged();
    } finally {
      _isFlushing = false;
      _emitStatusChanged();
    }
  }

  void _connect() {
    if (!CloudSyncConfig.isCloudEnabled || _disposed) return;
    final wsUrl = CloudSyncConfig.syncWebSocketUrl;
    if (wsUrl.isEmpty) return;

    try {
      _channel = WebSocketChannel.connect(Uri.parse(wsUrl));
      _channelSub = _channel!.stream.listen(
        _handleMessage,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: true,
      );

      _connected = true;
      _lastError = null;
      _sendHello();
      unawaited(flush());
      _emitStatusChanged();
    } catch (_) {
      _connected = false;
      _lastError = 'تعذر فتح اتصال المزامنة.';
      _scheduleReconnect();
      _emitStatusChanged();
    }
  }

  void _onDisconnected() {
    _connected = false;
    _lastError = 'تم قطع الاتصال بخادم المزامنة.';
    _scheduleReconnect();
    _emitStatusChanged();
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectTimer?.isActive == true) return;
    _reconnectTimer = Timer(reconnectDelay, () {
      _reconnectTimer?.cancel();
      _connect();
    });
  }

  void _sendHello() {
    if (_channel == null) return;
    final hello = <String, dynamic>{
      'type': 'hello',
      'deviceId': _deviceId,
      'userId': CloudSyncConfig.syncUserId,
      'projectId': CloudSyncConfig.syncProjectId,
      'lastServerClock': _lastServerClock,
    };
    _channel!.sink.add(jsonEncode(hello));
  }

  Future<void> _handleMessage(dynamic raw) async {
    if (raw is! String) return;
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = msg['type'];
    if (type == 'ack') {
      final acked = (msg['ackedChangeIds'] as List<dynamic>? ?? <dynamic>[])
          .map((e) => e.toString())
          .toSet();
      if (acked.isNotEmpty) {
        _pendingQueue.removeWhere((c) => acked.contains(c['changeId']));
        await _saveQueue();
        _lastSyncedAtMs = DateTime.now().millisecondsSinceEpoch;
        _lastError = null;
        _emitStatusChanged();
      }
      final clock = msg['serverClock'];
      if (clock is int) {
        _lastServerClock = clock;
        await _prefs?.setInt(_lastServerClockKey, _lastServerClock);
      }
      return;
    }

    if (type == 'remote_state') {
      final state = msg['state'];
      if (state is Map<String, dynamic> && _onRemoteState != null) {
        await _onRemoteState!(state);
        _lastSyncedAtMs = DateTime.now().millisecondsSinceEpoch;
        _lastError = null;
        _emitStatusChanged();
      }
      return;
    }

    if (type != 'remote_changes') return;

    final changes = (msg['changes'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map>()
        .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
        .toList();

    for (final change in changes) {
      final remoteDeviceId = (change['deviceId'] ?? '').toString();
      if (remoteDeviceId == _deviceId) continue;

      final collection = (change['collection'] ?? '').toString();
      final id = (change['id'] ?? '').toString();
      if (collection.isEmpty || id.isEmpty) continue;

      final entityKey = '$collection:$id';
      final remoteVersion = (change['updatedAt'] as num?)?.toInt() ?? 0;
      final localVersion = _entityVersions[entityKey] ?? 0;

      if (remoteVersion < localVersion) {
        if (_onConflict != null) {
          final localChange = _pendingQueue.lastWhere(
            (c) => c['collection'] == collection && c['id'] == id,
            orElse: () => <String, dynamic>{},
          );
          await _onConflict!(entityKey, localChange, change);
        }
        continue;
      }

      _entityVersions[entityKey] = remoteVersion;
      await _saveEntityVersions();

      if (_onRemoteChange != null) {
        await _onRemoteChange!(change);
        _lastSyncedAtMs = DateTime.now().millisecondsSinceEpoch;
        _lastError = null;
        _emitStatusChanged();
      }
    }

    final clock = msg['serverClock'];
    if (clock is int) {
      _lastServerClock = clock;
      await _prefs?.setInt(_lastServerClockKey, _lastServerClock);
    }
  }

  Future<void> _ensureStorageReady() async {
    if (_prefs != null && _deviceId.isNotEmpty) return;
    _prefs = await SharedPreferences.getInstance();
    _deviceId = _prefs!.getString(_deviceIdKey) ?? _generateDeviceId();
    await _prefs!.setString(_deviceIdKey, _deviceId);
    _lastServerClock = _prefs!.getInt(_lastServerClockKey) ?? 0;
    _pendingQueue = _readQueue();
    _entityVersions = _readEntityVersions();
  }

  void _emitStatusChanged() {
    _onStatusChanged?.call();
  }

  List<Map<String, dynamic>> _readQueue() {
    if (_prefs == null) return <Map<String, dynamic>>[];
    final raw = _prefs!.getString(_queueKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Map<String, int> _readEntityVersions() {
    if (_prefs == null) return <String, int>{};
    final raw = _prefs!.getString(_entityVersionKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return <String, int>{};
    }
  }

  Future<void> _saveQueue() async {
    await _prefs?.setString(_queueKey, jsonEncode(_pendingQueue));
  }

  Future<void> _saveEntityVersions() async {
    await _prefs?.setString(_entityVersionKey, jsonEncode(_entityVersions));
  }

  String _generateDeviceId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return 'dev_$now';
  }

  String _generateChangeId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return 'chg_${_deviceId}_$now';
  }
}
