/// Translates raw Dart/HTTP/Socket sync exceptions into concise, clinician-friendly
/// messages so internal server IPs, ports, URIs, and stack-style errors never appear
/// in the UI or Sync History.
class SyncErrorFormatter {
  static const String offlineBannerMessage =
      'Device is offline. Records are safely saved locally — connect to Wi-Fi to sync (patient records sync automatically; queued form scans sync when started).';

  static const String serverUnreachableMessage =
      'Unable to reach the central server right now. Records are safely saved on this device — connect to Wi-Fi to sync.';

  static const String offlineHistoryMessage =
      'No connection to server — sync paused while offline';

  static const String timeoutMessage =
      'Central server took too long to respond. Your records are safe locally and will retry automatically.';

  static const String timeoutHistoryMessage =
      'Server timed out — will retry automatically';

  static const String unauthorizedMessage =
      'Device authorization or session expired. Please sign in again or contact an administrator.';

  static const String unauthorizedHistoryMessage =
      'Authorization required — please sign in again';

  static const String serverBusyMessage =
      'Central server is temporarily busy. Your records are safe locally and will sync shortly.';

  static const String serverBusyHistoryMessage =
      'Server temporarily busy — will retry shortly';

  static const String genericSyncMessage =
      'Could not complete sync right now. Your records remain safely saved on this device.';

  static const String genericHistoryMessage =
      'Sync paused due to a temporary server issue';

  /// Returns `true` when [error] represents an offline, unreachable-network,
  /// DNS, connection-refused, or dropped-socket condition rather than a data/app bug.
  static bool isNetworkError(Object error) {
    final s = error.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('clientexception') ||
        s.contains('network is unreachable') ||
        s.contains('errno = 101') ||
        s.contains('errno = 113') ||
        s.contains('errno = 111') ||
        s.contains('errno = 7') ||
        s.contains('connection refused') ||
        s.contains('connection failed') ||
        s.contains('failed host lookup') ||
        s.contains('connection reset') ||
        s.contains('connection closed') ||
        s.contains('software caused connection abort') ||
        s.contains('broken pipe') ||
        s.contains('failed to fetch') ||
        s.contains('xmlhttprequest') ||
        s.contains('offline') ||
        s.contains('no route to host') ||
        s.contains('network error') ||
        s.contains('server unreachable') ||
        s.contains('cannot reach');
  }

  /// Returns `true` when [error] represents a request timeout.
  static bool isTimeoutError(Object error) {
    final s = error.toString().toLowerCase();
    return s.contains('timeoutexception') ||
        s.contains('timed out') ||
        s.contains('status 504') ||
        s.contains('http 504');
  }

  /// Returns `true` when a stored history message represents an offline/network
  /// postponement rather than a hard sync failure.
  static bool isOfflineHistoryMessage(String? message) {
    if (message == null || message.trim().isEmpty) return false;
    final lower = message.toLowerCase();
    return lower == offlineHistoryMessage.toLowerCase() ||
        lower == timeoutHistoryMessage.toLowerCase() ||
        isNetworkError(message) ||
        isTimeoutError(message) ||
        lower.contains('sync postponed') ||
        lower.contains('no connection to server');
  }

  /// Formats any exception into a safe, human-readable message for banners/alerts.
  static String formatForUser(Object error, {bool isDeviceOffline = false}) {
    if (isDeviceOffline) return offlineBannerMessage;
    if (isTimeoutError(error)) return timeoutMessage;
    if (isNetworkError(error)) return serverUnreachableMessage;

    final s = error.toString().toLowerCase();
    if (s.contains('401') ||
        s.contains('403') ||
        s.contains('unauthorized') ||
        s.contains('forbidden') ||
        s.contains('not approved') ||
        s.contains('revoked')) {
      return unauthorizedMessage;
    }
    if (s.contains('429') ||
        s.contains('502') ||
        s.contains('503') ||
        s.contains('overloaded') ||
        s.contains('temporarily unavailable')) {
      return serverBusyMessage;
    }
    return genericSyncMessage;
  }

  /// Formats any exception into a short, clean single-line summary for Sync History.
  static String formatForHistory(Object error) {
    if (isTimeoutError(error)) return timeoutHistoryMessage;
    if (isNetworkError(error)) return offlineHistoryMessage;

    final s = error.toString().toLowerCase();
    if (s.contains('401') ||
        s.contains('403') ||
        s.contains('unauthorized') ||
        s.contains('forbidden') ||
        s.contains('not approved') ||
        s.contains('revoked')) {
      return unauthorizedHistoryMessage;
    }
    if (s.contains('429') ||
        s.contains('502') ||
        s.contains('503') ||
        s.contains('overloaded')) {
      return serverBusyHistoryMessage;
    }
    return genericHistoryMessage;
  }

  /// Defensive display sanitizer for any legacy or pre-existing raw error string
  /// (e.g., cached in memory or passed directly to UI widgets).
  static String sanitizeForDisplay(String? rawMessage) {
    if (rawMessage == null || rawMessage.trim().isEmpty) {
      return 'Success';
    }
    final lower = rawMessage.toLowerCase();
    final looksTechnical = lower.contains('clientexception') ||
        lower.contains('socketexception') ||
        lower.contains('uri=http') ||
        lower.contains('errno =') ||
        lower.contains('os error:') ||
        lower.contains('address =') ||
        lower.contains('exception:');
    if (looksTechnical) {
      return formatForHistory(rawMessage);
    }
    return rawMessage.trim();
  }
}
