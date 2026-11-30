import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'http_central_api_service.dart';

/// Callback type for SSE sync events
typedef SseSyncCallback = void Function(Map<String, dynamic> eventData);

/// Service that connects to the central server's SSE endpoint
/// for real-time sync notifications. When the server pushes a
/// `sync_update` event, the callback fires immediately so the
/// SyncViewModel can trigger an instant pull.
class SseSyncService {
  final HttpCentralApiService _apiService;
  final SseSyncCallback? onSyncEvent;
  String _deviceId;

  http.Client? _client;
  StreamSubscription<String>? _subscription;
  Timer? _reconnectTimer;
  bool _isConnected = false;
  bool _isDisposed = false;
  int _reconnectAttempts = 0;
  static const int _maxReconnectDelaySec = 15;
  final http.Client Function()? _clientFactory;

  /// Minimum gap between two consecutive SSE-triggered sync calls.
  /// Events arriving inside this window are coalesced into one trailing pull
  /// instead of firing rapid-fire pulls or dropping back-to-back edits for 30s.
  static const Duration _sseDebounce = Duration(seconds: 3);
  DateTime? _lastSseSyncAt;
  Timer? _trailingSyncTimer;
  Map<String, dynamic>? _queuedSseEvent;

  SseSyncService({
    HttpCentralApiService? apiService,
    this.onSyncEvent,
    String? deviceId,
    this._clientFactory,
  })  : _apiService = apiService ?? HttpCentralApiService(),
        _deviceId = deviceId ?? 'dev-local';

  String get deviceId => _deviceId;
  bool get isConnected => _isConnected;

  /// Updates the SSE client deviceId (e.g. once device registration resolves)
  /// and reconnects if currently streaming so server excludeDeviceId matches.
  void updateDeviceId(String newDeviceId) {
    final trimmed = newDeviceId.trim();
    if (trimmed.isEmpty || trimmed == _deviceId) return;
    _deviceId = trimmed;
    if (_isConnected && !_isDisposed) {
      reconnect();
    }
  }

  /// Start listening for SSE events from the central server
  Future<void> connect() async {
    if (_isDisposed) return;
    if (_isConnected) return;

    final baseUrl = _apiService.baseUrl;
    final url = '$baseUrl/api/events?deviceId=${Uri.encodeComponent(deviceId)}';

    if (kDebugMode && (_reconnectAttempts <= 2 || _reconnectAttempts % 10 == 0)) {
      debugPrint('[SSE] Connecting to $url ...');
    }

    try {
      _client = _clientFactory != null ? _clientFactory() : http.Client();
      final request = http.Request('GET', Uri.parse(url));
      request.headers['Accept'] = 'text/event-stream';
      request.headers['Cache-Control'] = 'no-cache';

      final response = await _client!.send(request).timeout(
        const Duration(seconds: 5),
      );

      if (response.statusCode != 200) {
        if (kDebugMode && (_reconnectAttempts <= 2 || _reconnectAttempts % 10 == 0)) {
          debugPrint('[SSE] Server returned ${response.statusCode}, will retry');
        }
        _scheduleReconnect();
        return;
      }

      _isConnected = true;
      _reconnectAttempts = 0;

      if (kDebugMode) {
        debugPrint('[SSE] \u2713 Connected to real-time event stream');
      }

      // Parse SSE stream line-by-line
      String? currentEvent;
      String? currentData;

      _subscription = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (line.startsWith('event: ')) {
            currentEvent = line.substring(7).trim();
          } else if (line.startsWith('data: ')) {
            currentData = line.substring(6).trim();
          } else if (line.isEmpty && currentEvent != null && currentData != null) {
            // End of SSE message block
            _handleEvent(currentEvent!, currentData!);
            currentEvent = null;
            currentData = null;
          }
        },
        onError: (error) {
          if (kDebugMode) {
            debugPrint('[SSE] Stream error: $error');
          }
          _isConnected = false;
          if (!_isDisposed) _scheduleReconnect();
        },
        onDone: () {
          if (kDebugMode) {
            debugPrint('[SSE] Stream closed by server');
          }
          _isConnected = false;
          if (!_isDisposed) _scheduleReconnect();
        },
        cancelOnError: false,
      );
    } catch (e) {
      if (kDebugMode && (_reconnectAttempts <= 2 || _reconnectAttempts % 10 == 0)) {
        debugPrint('[SSE] Connection failed: $e');
      }
      _isConnected = false;
      if (!_isDisposed) _scheduleReconnect();
    }
  }

  /// Resets the current SSE stream and immediately reconnects without marking
  /// the service permanently disposed.
  Future<void> reconnect() async {
    if (_isDisposed) return;
    _reconnectTimer?.cancel();
    _reconnectAttempts = 0;
    _cleanup();
    await connect();
  }

  void _handleEvent(String eventType, String data) {
    if (eventType == 'heartbeat') {
      // Server keepalive — ignore silently
      return;
    }

    if (eventType == 'connected') {
      if (kDebugMode) {
        debugPrint('[SSE] Server confirmed connection: $data');
      }
      return;
    }

    if (eventType == 'sync_update') {
      if (kDebugMode) {
        debugPrint('[SSE] 📡 Received sync_update: $data');
      }
      try {
        final parsed = jsonDecode(data) as Map<String, dynamic>;
        final String action = parsed['action']?.toString() ?? '';

        // Only trigger a pull for events that carry actual patient/visit/camp
        // data changes.  Device, user, and tenant metadata events do NOT affect
        // the patient panel and must NOT wake up a sync — they would cause the
        // device_upsert → pullNow → (nothing) → device_upsert loop.
        const Set<String> dataChangeActions = {
          'push',           // another device pushed patients/visits
          'patient_delete', // a patient was deleted remotely
          'visit_delete',   // a visit was deleted remotely
          'camp_upsert',    // camp list changed
          'camp_delete',    // camp removed
          'lookup_delete',  // lookup item removed
        };
        if (!dataChangeActions.contains(action)) {
          if (kDebugMode) {
            debugPrint('[SSE] ⏭ Ignoring non-data SSE action: $action');
          }
          return;
        }

        // Skip push events that carry 0 actual records — the server sends
        // these when a push contained nothing new.
        if (action == 'push') {
          final int patients = (parsed['patients'] as num?)?.toInt() ?? 0;
          final int visits = (parsed['visits'] as num?)?.toInt() ?? 0;
          final int deletedPatients = (parsed['deleted_patients'] as num?)?.toInt() ?? 0;
          final int deletedVisits = (parsed['deleted_visits'] as num?)?.toInt() ?? 0;
          final int camps = (parsed['camps'] as num?)?.toInt() ?? 0;
          if (patients == 0 && visits == 0 && deletedPatients == 0 && deletedVisits == 0 && camps == 0) {
            if (kDebugMode) {
              debugPrint('[SSE] ⏭ Skipping empty-push sync_update (nothing to pull)');
            }
            return;
          }
        }

        // Coalesced throttle: fire immediately when idle; if another data
        // change arrives inside the cooldown window, coalesce into one
        // trailing pull at window end so consecutive edits are never dropped.
        final now = DateTime.now();
        if (_lastSseSyncAt != null &&
            now.difference(_lastSseSyncAt!) < _sseDebounce) {
          final remaining = _sseDebounce - now.difference(_lastSseSyncAt!);
          _queuedSseEvent = parsed;
          if (_trailingSyncTimer == null || !_trailingSyncTimer!.isActive) {
            _trailingSyncTimer = Timer(remaining, () {
              final queued = _queuedSseEvent;
              _queuedSseEvent = null;
              if (!_isDisposed && queued != null) {
                _lastSseSyncAt = DateTime.now();
                onSyncEvent?.call(queued);
              }
            });
          }
          if (kDebugMode) {
            debugPrint('[SSE] ⏱ Coalesced sync_update (trailing pull in ${remaining.inMilliseconds}ms)');
          }
          return;
        }
        _trailingSyncTimer?.cancel();
        _trailingSyncTimer = null;
        _queuedSseEvent = null;
        _lastSseSyncAt = now;

        onSyncEvent?.call(parsed);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[SSE] Failed to parse event data: $e');
        }
      }
      return;
    }

    if (kDebugMode) {
      debugPrint('[SSE] Unknown event type: $eventType');
    }
  }

  /// Exponential backoff: 1s, 2s, 4s, 8s, 15s (capped)
  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _cleanup();

    final delaySec = _reconnectAttempts < 4
        ? (1 << _reconnectAttempts) // 1, 2, 4, 8
        : _maxReconnectDelaySec;
    _reconnectAttempts++;

    if (kDebugMode && (_reconnectAttempts <= 2 || _reconnectAttempts % 10 == 0)) {
      debugPrint('[SSE] Reconnecting in ${delaySec}s (attempt $_reconnectAttempts)...');
    }

    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (!_isDisposed) connect();
    });
  }

  void _cleanup() {
    _trailingSyncTimer?.cancel();
    _trailingSyncTimer = null;
    _queuedSseEvent = null;
    _subscription?.cancel();
    _subscription = null;
    _client?.close();
    _client = null;
    _isConnected = false;
  }

  /// Disconnect and stop reconnecting
  void dispose() {
    _isDisposed = true;
    _reconnectTimer?.cancel();
    _cleanup();
    if (kDebugMode) {
      debugPrint('[SSE] Disposed');
    }
  }
}
