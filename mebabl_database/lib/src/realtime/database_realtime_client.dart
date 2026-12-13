import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mebabl_core/mebabl_core.dart';
import 'package:signalr_hub/signalr_client.dart';

import 'database_realtime_event.dart';
import 'document_snapshot.dart';
import 'query_snapshot.dart';
import '../common/database_contract_validation.dart';
import '../documents/document.dart';
import '../query/query_page.dart';

/// Owns SignalR connections used by Database snapshot listeners.
/// User connections use Core's refresh-aware Auth provider; public listeners
/// use the limited Public Application JWT. Reconnect always restores groups.
class DatabaseRealtimeClient {
  final MebablCore core;
  final Map<bool, _DatabaseRealtimeConnection> _connections = {};
  bool _disposed = false;

  DatabaseRealtimeClient({required this.core});

  Stream<DocumentSnapshot> watchDocument({
    required String collectionCode,
    required String documentId,
    required bool publicApplication,
    required Future<Document?> Function() read,
    Duration debounce = const Duration(milliseconds: 60),
  }) {
    final code = _normalizeCode(collectionCode);
    final id = _normalizeGuid(documentId, 'documentId');
    final key = 'document:$code:${id.replaceAll('-', '').toLowerCase()}';
    final connection = _connection(publicApplication);

    return _watch<DocumentSnapshot>(
      connection: connection,
      subscriptionId: key,
      subscribe: () => connection.subscribeDocument(code, id),
      unsubscribe: () => connection.unsubscribeDocument(code, id),
      debounce: debounce,
      matches: (event) =>
          event.type == 'reconnected' ||
          (event.type == 'documentChanged' &&
              event.collectionCode == code &&
              event.documentId?.toLowerCase() == id.toLowerCase()),
      read: read,
      createSnapshot: (document, initial, eventId) => DocumentSnapshot(
        document: document as Document?,
        isInitial: initial,
        eventId: eventId,
      ),
      documentMode: true,
    );
  }

  Stream<QuerySnapshot> watchQuery({
    required String collectionCode,
    required bool publicApplication,
    required Future<QueryPage> Function() execute,
    Duration debounce = const Duration(milliseconds: 80),
  }) {
    final code = _normalizeCode(collectionCode);
    final key = 'collection:$code';
    final connection = _connection(publicApplication);

    return _watch<QuerySnapshot>(
      connection: connection,
      subscriptionId: key,
      subscribe: () => connection.subscribeCollection(code),
      unsubscribe: () => connection.unsubscribeCollection(code),
      debounce: debounce,
      matches: (event) =>
          event.type == 'reconnected' ||
          (event.type == 'collectionInvalidated' &&
              event.collectionCode == code),
      read: execute,
      createSnapshot: (page, initial, eventId) => QuerySnapshot(
        page: page as QueryPage,
        isInitial: initial,
        eventId: eventId,
      ),
      documentMode: false,
    );
  }

  Stream<T> _watch<T>({
    required _DatabaseRealtimeConnection connection,
    required String subscriptionId,
    required Future<Object?> Function() subscribe,
    required Future<void> Function() unsubscribe,
    required Duration debounce,
    required bool Function(DatabaseRealtimeEvent) matches,
    required Future<Object?> Function() read,
    required T Function(Object?, bool, String?) createSnapshot,
    required bool documentMode,
  }) {
    if (_disposed) {
      return Stream<T>.error(StateError('DatabaseRealtimeClient is disposed.'));
    }

    late final StreamController<T> controller;
    StreamSubscription<DatabaseRealtimeEvent>? eventSubscription;
    Timer? debounceTimer;
    Timer? subscribeRetryTimer;
    var subscribeRetryAttempt = 0;
    var subscribeStarting = false;
    var cancelled = false;
    var released = false;
    var eventStreamDone = false;
    var loading = false;
    var refreshPending = false;
    var initial = true;
    String? currentEventId;
    var latestDocumentVersion = 0;
    final seenEventIds = <String>{};

    Future<void> release() async {
      if (released) return;
      released = true;
      cancelled = true;
      debounceTimer?.cancel();
      subscribeRetryTimer?.cancel();
      if (!eventStreamDone) {
        await eventSubscription?.cancel();
      }
      try {
        await unsubscribe();
      } catch (_) {
        // Listener cleanup is best-effort after a transport failure or revoke.
      }
    }

    Future<void> closeAfterRelease() async {
      await release();
      await controller.close();
    }

    late void Function(String? eventId) scheduleRefresh;
    late Future<void> Function() startSubscription;
    late void Function() scheduleSubscribeRetry;

    Future<void> refresh() async {
      if (cancelled) return;
      if (loading) {
        refreshPending = true;
        return;
      }
      loading = true;
      refreshPending = false;
      try {
        final value = await read();
        if (cancelled) return;
        if (documentMode && value is Document) {
          if (value.version < latestDocumentVersion) return;
          latestDocumentVersion = value.version;
        }
        controller.add(createSnapshot(value, initial, currentEventId));
        initial = false;
        currentEventId = null;
      } on MebablException catch (error, stackTrace) {
        if (cancelled) return;
        controller.addError(error, stackTrace);
        if (error.isUnauthorized || error.isForbidden) {
          unawaited(closeAfterRelease());
        }
      } catch (error, stackTrace) {
        if (!cancelled) controller.addError(error, stackTrace);
      } finally {
        loading = false;
        if (refreshPending && !cancelled) scheduleRefresh(null);
      }
    }

    scheduleRefresh = (String? eventId) {
      if (cancelled) return;
      currentEventId = eventId ?? currentEventId;
      debounceTimer?.cancel();
      debounceTimer = Timer(debounce, () => unawaited(refresh()));
    };

    scheduleSubscribeRetry = () {
      if (cancelled || released) return;
      const delays = <int>[2, 5, 10, 20, 30];
      final seconds =
          delays[subscribeRetryAttempt < delays.length
              ? subscribeRetryAttempt
              : delays.length - 1];
      subscribeRetryAttempt++;
      subscribeRetryTimer?.cancel();
      subscribeRetryTimer = Timer(Duration(seconds: seconds), () {
        unawaited(startSubscription());
      });
    };

    startSubscription = () async {
      if (cancelled || released || subscribeStarting) return;
      subscribeStarting = true;
      try {
        await subscribe();
        subscribeRetryAttempt = 0;
        subscribeRetryTimer?.cancel();
        subscribeRetryTimer = null;
        await refresh();
      } catch (error, stackTrace) {
        if (!cancelled) {
          controller.addError(error, stackTrace);
          final authDenied =
              error is MebablException &&
              (error.isUnauthorized || error.isForbidden);
          if (authDenied) {
            unawaited(closeAfterRelease());
          } else {
            // Keep the snapshot stream alive when the app starts offline or
            // SignalR is temporarily unavailable. The next attempt restores
            // the subscription once the transport is healthy again.
            scheduleSubscribeRetry();
          }
        }
      } finally {
        subscribeStarting = false;
      }
    };

    controller = StreamController<T>(
      sync: true,
      onListen: () {
        eventSubscription = connection.events.listen(
          (event) {
            if (event.type == 'subscriptionRevoked' &&
                event.subscriptionId == subscriptionId) {
              controller.addError(
                const MebablException(
                  message:
                      'Database listener access was revoked by Security Rules.',
                  statusCode: 403,
                  serverCode: 'database_listener_revoked',
                ),
              );
              unawaited(closeAfterRelease());
              return;
            }
            if (!matches(event)) return;
            final eventId = event.eventId;
            if (eventId != null && !seenEventIds.add(eventId)) return;
            if (seenEventIds.length > 256) seenEventIds.clear();
            if (documentMode &&
                event.version != null &&
                event.version! <= latestDocumentVersion) {
              return;
            }
            scheduleRefresh(eventId);
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!cancelled) controller.addError(error, stackTrace);
          },
          onDone: () {
            eventStreamDone = true;
            if (!cancelled) unawaited(closeAfterRelease());
          },
        );

        unawaited(startSubscription());
      },
      onCancel: release,
    );
    return controller.stream;
  }

  _DatabaseRealtimeConnection _connection(bool publicApplication) {
    if (_disposed) throw StateError('DatabaseRealtimeClient is disposed.');
    return _connections.putIfAbsent(
      publicApplication,
      () => _DatabaseRealtimeConnection(
        core: core,
        publicApplication: publicApplication,
      ),
    );
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final connections = _connections.values.toList(growable: false);
    _connections.clear();
    for (final connection in connections) {
      await connection.dispose();
    }
  }

  static String _normalizeCode(String value) {
    final code = value.trim().toLowerCase();
    if (code.isEmpty ||
        code.length > 100 ||
        !RegExp(r'^[a-z0-9][a-z0-9_]*$').hasMatch(code)) {
      throw ArgumentError.value(
        value,
        'collectionCode',
        'Invalid collection code.',
      );
    }
    return code;
  }

  static String _normalizeGuid(String value, String name) =>
      DatabaseContractValidation.normalizeGuid(value, name);
}

class _DatabaseRealtimeConnection with WidgetsBindingObserver {
  final MebablCore core;
  final bool publicApplication;
  final StreamController<DatabaseRealtimeEvent> _events =
      StreamController<DatabaseRealtimeEvent>.broadcast(sync: true);
  final Map<String, _HubSubscription> _subscriptions = {};
  late final HubConnection _hub;
  Future<void> _operationTail = Future<void>.value();
  Timer? _heartbeat;
  Timer? _manualReconnect;
  int _manualReconnectAttempt = 0;
  bool _started = false;
  bool _disposed = false;
  bool _intentionalStop = false;
  Future<void>? _starting;

  _DatabaseRealtimeConnection({
    required this.core,
    required this.publicApplication,
  }) {
    WidgetsBinding.instance.addObserver(this);
    final hubUrl = Uri.parse(
      core.config.baseUrl,
    ).resolve('/hubs/database').toString();
    final options = HttpConnectionOptions(
      accessTokenFactory: _getValidAccessToken,
    );
    _hub = HubConnectionBuilder()
        .withUrl(hubUrl, options: options)
        .withAutomaticReconnect(retryDelays: <int>[2000, 5000, 10000, 20000])
        .build();
    _hub.invocationTimeout = const Duration(seconds: 12);

    _hub.on(
      'documentChanged',
      (parameters) => _handlePayload('documentChanged', parameters),
    );
    _hub.on(
      'collectionInvalidated',
      (parameters) => _handlePayload('collectionInvalidated', parameters),
    );
    _hub.on(
      'subscriptionRevoked',
      (parameters) => _handlePayload('subscriptionRevoked', parameters),
    );
    _hub.onreconnected(({connectionId}) {
      _manualReconnectAttempt = 0;
      unawaited(_restoreSubscriptions());
    });
    _hub.onclose(({Object? error}) {
      _started = false;
      _heartbeat?.cancel();
      if (!_disposed && !_intentionalStop) {
        _events.addError(
          error ?? StateError('Database Realtime connection closed.'),
        );
        _scheduleManualReconnect();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_disposed &&
        _subscriptions.isNotEmpty) {
      unawaited(_recoverAfterResume());
    }
  }

  Stream<DatabaseRealtimeEvent> get events => _events.stream;

  Future<String> _getValidAccessToken() async {
    final token = publicApplication
        ? await core.applicationAuth.getValidApplicationToken()
        : await core.getValidUserAccessToken();
    if (token == null || token.trim().isEmpty) {
      throw StateError(
        publicApplication
            ? 'A valid public Application token is not available.'
            : 'A valid User token is not available. Initialize mebabl_auth before listening.',
      );
    }
    return token;
  }

  Future<void> subscribeCollection(String collectionCode) => _serialized(
    () async {
      _ensureUsable();
      await _ensureStarted();
      final key = 'collection:$collectionCode';
      final existing = _subscriptions[key];
      if (existing != null) {
        existing.references++;
        return;
      }
      await _hub.invoke('SubscribeCollection', args: <Object>[collectionCode]);
      _subscriptions[key] = _HubSubscription(
        method: 'SubscribeCollection',
        args: <Object>[collectionCode],
      );
    },
  );

  Future<void> unsubscribeCollection(String collectionCode) =>
      _serialized(() async {
        final key = 'collection:$collectionCode';
        final existing = _subscriptions[key];
        if (existing == null) return;
        existing.references--;
        if (existing.references > 0) return;
        _subscriptions.remove(key);
        if (_started && !_disposed) {
          await _hub.invoke(
            'UnsubscribeCollection',
            args: <Object>[collectionCode],
          );
          await _stopWhenIdle();
        }
      });

  Future<void> subscribeDocument(
    String collectionCode,
    String documentId,
  ) => _serialized(() async {
    _ensureUsable();
    await _ensureStarted();
    final key =
        'document:$collectionCode:${documentId.replaceAll('-', '').toLowerCase()}';
    final existing = _subscriptions[key];
    if (existing != null) {
      existing.references++;
      return;
    }
    await _hub.invoke(
      'SubscribeDocument',
      args: <Object>[collectionCode, documentId],
    );
    _subscriptions[key] = _HubSubscription(
      method: 'SubscribeDocument',
      args: <Object>[collectionCode, documentId],
    );
  });

  Future<void> unsubscribeDocument(
    String collectionCode,
    String documentId,
  ) => _serialized(() async {
    final key =
        'document:$collectionCode:${documentId.replaceAll('-', '').toLowerCase()}';
    final existing = _subscriptions[key];
    if (existing == null) return;
    existing.references--;
    if (existing.references > 0) return;
    _subscriptions.remove(key);
    if (_started && !_disposed) {
      await _hub.invoke(
        'UnsubscribeDocument',
        args: <Object>[collectionCode, documentId],
      );
      await _stopWhenIdle();
    }
  });

  Future<void> _ensureStarted() async {
    if (_started) return;
    final pending = _starting;
    if (pending != null) {
      await pending;
      return;
    }
    final future = _hub.start();
    _starting = future;
    try {
      await future;
      _started = true;
      _heartbeat?.cancel();
      _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(_revalidate());
      });
    } finally {
      if (identical(_starting, future)) _starting = null;
    }
  }

  Future<void> _stopWhenIdle() async {
    if (_subscriptions.isNotEmpty || !_started || _disposed) return;
    _heartbeat?.cancel();
    _heartbeat = null;
    _started = false;
    _intentionalStop = true;
    try {
      await _hub.stop(timeout: const Duration(seconds: 3));
    } catch (_) {
      // The last listener is already gone; release local connection state.
    } finally {
      _intentionalStop = false;
    }
  }

  Future<void> _recoverAfterResume() async {
    if (_disposed || _subscriptions.isEmpty) return;

    var responsive = false;
    try {
      responsive = await _hub.probeConnection().timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {
      responsive = false;
    }

    if (_disposed || _subscriptions.isEmpty) return;
    if (responsive && _started) {
      try {
        await _hub.invoke(
          'RevalidateSubscriptions',
          timeout: const Duration(seconds: 8),
        );
        return;
      } catch (_) {
        // The endpoint may be reachable while the existing WebSocket is stale.
        // Recreate the SignalR connection and restore every listener below.
      }
    }

    try {
      await _serialized(() async {
        if (_disposed || _subscriptions.isEmpty) return;
        _manualReconnect?.cancel();
        _manualReconnect = null;
        _intentionalStop = true;
        try {
          if (_started) {
            await _hub.stop(timeout: const Duration(seconds: 3));
          }
        } catch (_) {
          // A stale mobile socket may not complete a normal stop handshake.
        } finally {
          _intentionalStop = false;
        }
        _started = false;
        _heartbeat?.cancel();
        _heartbeat = null;
        await _ensureStarted();
        for (final subscription in _subscriptions.values.toList(
          growable: false,
        )) {
          await _hub.invoke(subscription.method, args: subscription.args);
        }
        _events.add(const DatabaseRealtimeEvent(type: 'reconnected'));
        _manualReconnectAttempt = 0;
      });
    } catch (error, stackTrace) {
      if (!_disposed) {
        _events.addError(error, stackTrace);
        _scheduleManualReconnect();
      }
    }
  }

  void _scheduleManualReconnect() {
    if (_disposed ||
        _subscriptions.isEmpty ||
        _manualReconnect?.isActive == true) {
      return;
    }
    const delays = <int>[2, 5, 10, 20, 30, 60];
    final index = _manualReconnectAttempt.clamp(0, delays.length - 1).toInt();
    _manualReconnectAttempt++;
    _manualReconnect = Timer(Duration(seconds: delays[index]), () {
      unawaited(_restartAfterTerminalDisconnect());
    });
  }

  Future<void> _restartAfterTerminalDisconnect() async {
    if (_disposed || _subscriptions.isEmpty) return;
    try {
      await _serialized(() async {
        if (_disposed || _subscriptions.isEmpty || _started) return;
        await _ensureStarted();
        for (final subscription in _subscriptions.values.toList(
          growable: false,
        )) {
          await _hub.invoke(subscription.method, args: subscription.args);
        }
        _events.add(const DatabaseRealtimeEvent(type: 'reconnected'));
        _manualReconnectAttempt = 0;
      });
    } catch (error, stackTrace) {
      if (!_disposed) {
        _events.addError(error, stackTrace);
        _scheduleManualReconnect();
      }
    }
  }

  Future<void> _revalidate() async {
    if (_disposed || !_started) return;
    try {
      await _hub.invoke(
        'RevalidateSubscriptions',
        timeout: const Duration(seconds: 10),
      );
    } catch (error, stackTrace) {
      if (!_disposed) _events.addError(error, stackTrace);
    }
  }

  Future<void> _restoreSubscriptions() async {
    if (_disposed) return;
    try {
      await _serialized(() async {
        for (final subscription in _subscriptions.values.toList(
          growable: false,
        )) {
          await _hub.invoke(subscription.method, args: subscription.args);
        }
        _events.add(const DatabaseRealtimeEvent(type: 'reconnected'));
      });
    } catch (error, stackTrace) {
      if (!_disposed) _events.addError(error, stackTrace);
    }
  }

  void _handlePayload(String type, List<Object?>? parameters) {
    if (parameters == null || parameters.isEmpty) return;
    final raw = parameters.first;
    if (raw is! Map) return;
    try {
      final json = Map<String, dynamic>.from(raw);
      _events.add(DatabaseRealtimeEvent.fromJson(type, json));
    } catch (error, stackTrace) {
      _events.addError(error, stackTrace);
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _operationTail = _operationTail.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  void _ensureUsable() {
    if (_disposed) {
      throw StateError('Database Realtime connection is disposed.');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    _manualReconnect?.cancel();
    _intentionalStop = true;
    try {
      if (_started) await _hub.stop(timeout: const Duration(seconds: 3));
    } catch (_) {
      // Dispose must release local listeners even if transport shutdown fails.
    } finally {
      _intentionalStop = false;
    }
    _started = false;
    await _events.close();
  }
}

class _HubSubscription {
  final String method;
  final List<Object> args;
  int references;

  _HubSubscription({
    required this.method,
    required this.args,
  }) : references = 1;
}
