import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:mebabl_chat/mebabl_chat.dart';

import 'mebabl_calls_service.dart';
import 'models/call_session.dart';
import 'models/mebabl_call_event.dart';

/// WebRTC call coordinator for the backend's existing RealtimeHub contract.
///
/// A single authenticated [MebablChatRealtimeClient] is shared with chat. The
/// backend sends online `incomingCall` notifications directly to the Account's
/// active SignalR connections. Calls automatically joins the Project
/// conversation group after an invitation so expiry and lifecycle events arrive
/// even before the invitation is accepted. The backend uses a peer-to-peer mesh,
/// so each joined participant establishes
/// a peer connection with every other joined participant. This is appropriate
/// only for small group sizes; it is not an SFU implementation.
class MebablCallClient {
  static const int defaultMaxMeshParticipants = 8;
  static const List<Map<String, dynamic>> defaultIceServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
  ];

  final MebablCallsService calls;
  final MebablChatRealtimeClient realtime;
  final String currentAccountId;
  final List<Map<String, dynamic>> iceServers;
  final int maxMeshParticipants;

  final StreamController<MebablCallEvent> _events =
      StreamController<MebablCallEvent>.broadcast();
  final StreamController<Object> _errors = StreamController<Object>.broadcast();
  final Map<String, RTCPeerConnection> _peerConnections = {};
  final Map<String, Future<RTCPeerConnection>> _pendingPeerConnections = {};
  final Map<String, int> _peerGenerations = {};
  final Map<String, MediaStream> _remoteStreams = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  final Map<String, _PacketCounters> _previousInboundPacketCounts = {};
  final Set<String> _offersCreated = {};
  final Set<String> _offersInProgress = {};

  StreamSubscription<MebablChatRealtimeEvent>? _realtimeSubscription;
  StreamSubscription<Object>? _realtimeErrorSubscription;
  MediaStream? _localStream;
  MebablCallSession? _activeCall;
  String? _activeCallId;
  Timer? _qualityTimer;
  bool _localAudioEnabled = true;
  bool _localVideoEnabled = true;
  bool _disposed = false;
  int _lifecycleGeneration = 0;

  MebablCallClient({
    required this.calls,
    required this.realtime,
    required this.currentAccountId,
    List<Map<String, dynamic>> iceServers = defaultIceServers,
    this.maxMeshParticipants = defaultMaxMeshParticipants,
  }) : iceServers = List<Map<String, dynamic>>.unmodifiable(iceServers) {
    _requireGuid(currentAccountId, 'currentAccountId');
    if (this.iceServers.isEmpty) {
      throw ArgumentError('At least one ICE server must be configured.');
    }
    if (maxMeshParticipants < 2 || maxMeshParticipants > 8) {
      throw ArgumentError.value(
        maxMeshParticipants,
        'maxMeshParticipants',
        'Peer-mesh calls support a client limit between 2 and 8 participants.',
      );
    }
  }

  Stream<MebablCallEvent> get events => _events.stream;
  Stream<Object> get errors => _errors.stream;
  bool get isConnected => realtime.isConnected;
  MebablCallSession? get activeCall => _activeCall;
  String? get activeCallId => _activeCallId;
  MediaStream? get localStream => _localStream;
  Map<String, MediaStream> get remoteStreams =>
      Map<String, MediaStream>.unmodifiable(_remoteStreams);
  bool get isAudioEnabled => _localAudioEnabled;
  bool get isVideoEnabled => _localVideoEnabled;

  /// Connects to the shared authenticated SignalR connection.
  ///
  /// Online invitees receive `incomingCall` on their authenticated SignalR
  /// connection. After receiving it, join the conversation through
  /// [MebablChatRealtimeClient.joinConversation] to receive conversation-scoped
  /// end/expiry updates while the invitation is still ringing.
  Future<void> connect() async {
    _ensureNotDisposed();
    _attachRealtimeListeners();
    await realtime.connect();
    await _rejoinActiveCallGroup();
  }

  /// Starts a direct call or rings every eligible member of a conversation.
  Future<MebablCallSession> startCall({
    required String conversationId,
    String callType = 'audio',
  }) async {
    _ensureCanStartCall();
    final conversation = _requireGuid(conversationId, 'conversationId');
    final type = _normalizeCallType(callType);
    await connect();
    await _prepareLocalMedia(type);

    try {
      final result = await realtime.invokeServerMethod(
        'StartCall',
        arguments: [conversation, type],
      );
      final callId = _readGuidResult(result, 'StartCall');
      _activeCallId = callId;
      _activeCall = await calls.getCall(callId: callId);
      if (_activeCall!.isActive) {
        await _syncJoinedParticipants(_activeCall!);
        await _publishMediaStateIfActive();
      }
      _startQualityReportingIfActive();
      _emitLocal('callStarted', {'callId': callId});
      return _activeCall!;
    } catch (_) {
      if (_activeCallId == null) await _releaseMediaAndPeers();
      rethrow;
    }
  }

  /// Starts a group call with selected conversation members.
  ///
  /// The backend automatically includes the current account, so [participantAccountIds]
  /// should normally contain the other users only.
  Future<MebablCallSession> startGroupCall({
    required String conversationId,
    required Iterable<String> participantAccountIds,
    String callType = 'audio',
  }) async {
    _ensureCanStartCall();
    final conversation = _requireGuid(conversationId, 'conversationId');
    final type = _normalizeCallType(callType);
    final participants = participantAccountIds
        .map((id) => _requireGuid(id, 'participantAccountIds').toLowerCase())
        .where((id) => id != currentAccountId.toLowerCase())
        .toSet()
        .toList(growable: false);
    if (participants.isEmpty) {
      throw ArgumentError('At least one other participant is required.');
    }
    if (participants.length + 1 > maxMeshParticipants) {
      throw ArgumentError.value(
        participants.length + 1,
        'participantAccountIds',
        'Peer-mesh calls are limited to $maxMeshParticipants total participants. Use an SFU for larger rooms.',
      );
    }

    await connect();
    await _prepareLocalMedia(type);
    try {
      final result = await realtime.invokeServerMethod(
        'StartGroupCall',
        arguments: [conversation, type, participants],
      );
      final callId = _readGuidResult(result, 'StartGroupCall');
      _activeCallId = callId;
      _activeCall = await calls.getCall(callId: callId);
      if (_activeCall!.isActive) {
        await _syncJoinedParticipants(_activeCall!);
        await _publishMediaStateIfActive();
      }
      _startQualityReportingIfActive();
      _emitLocal('callStarted', {'callId': callId});
      return _activeCall!;
    } catch (_) {
      if (_activeCallId == null) await _releaseMediaAndPeers();
      rethrow;
    }
  }

  /// Accepts an incoming invitation and creates peer connections to all
  /// participants who have already joined the call.
  Future<MebablCallSession> acceptCall(String callId) async {
    _ensureCanStartCall();
    final id = _requireGuid(callId, 'callId');
    await connect();
    final invitation = await calls.getCall(callId: id);
    if (invitation.isFinished) {
      throw StateError('This call invitation has already ended.');
    }
    await _prepareLocalMedia(invitation.callType);

    // Arm the call ID before invoking the Hub. The server can publish
    // callParticipantJoined and the first SDP offer before the invocation
    // response reaches this client.
    _activeCallId = id;
    try {
      await realtime.invokeServerMethod('AcceptCall', arguments: [id]);
    } catch (_) {
      await _releaseMediaAndPeers();
      _activeCall = null;
      _activeCallId = null;
      rethrow;
    }
    // Keep the local stream and call ID if the follow-up REST read fails; the
    // caller can retry refreshActiveCall without answering the invitation twice.
    _activeCall = await calls.getCall(callId: id);
    final localParticipant = _activeCall!.participantFor(currentAccountId);
    if (localParticipant == null || !localParticipant.isJoined) {
      await _releaseMediaAndPeers();
      _activeCall = null;
      _activeCallId = null;
      throw StateError('The invitation expired before it could be accepted.');
    }
    await _syncJoinedParticipants(_activeCall!);
    await _publishMediaStateIfActive();
    _startQualityReportingIfActive();
    _emitLocal('callAccepted', {'callId': id});
    return _activeCall!;
  }

  Future<void> declineCall(String callId) async {
    await connect();
    final id = _requireGuid(callId, 'callId');
    await realtime.invokeServerMethod('DeclineCall', arguments: [id]);
    _emitLocal('callDeclined', {'callId': id});
  }

  Future<void> cancelCall([String? callId]) async {
    await connect();
    final id = _resolveCallId(callId);
    await realtime.invokeServerMethod('CancelCall', arguments: [id]);
    await _finishLocalCall();
    _emitLocal('callCancelled', {'callId': id});
  }

  /// Ends the whole call. The backend validates whether the caller has this
  /// permission; a non-initiator should generally use [leaveCall].
  Future<void> endCall([String? callId]) async {
    await connect();
    final id = _resolveCallId(callId);
    await realtime.invokeServerMethod('EndCall', arguments: [id]);
    await _finishLocalCall();
    _emitLocal('callEndedLocally', {'callId': id});
  }

  /// Leaves the current call without ending it while other participants remain.
  Future<void> leaveCall([String? callId]) async {
    await connect();
    final id = _resolveCallId(callId);
    await realtime.invokeServerMethod('LeaveCall', arguments: [id]);
    await _finishLocalCall();
    _emitLocal('callLeft', {'callId': id});
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    _ensureNotDisposed();
    final stream = _localStream;
    if (stream == null) throw StateError('No local media stream is active.');
    for (final track in stream.getAudioTracks()) {
      track.enabled = enabled;
    }
    _localAudioEnabled = enabled;
    await _publishMediaStateIfActive();
    _emitLocal('localMediaStateChanged', {
      'isAudioEnabled': _localAudioEnabled,
      'isVideoEnabled': _localVideoEnabled,
    });
  }

  Future<void> setCameraEnabled(bool enabled) async {
    _ensureNotDisposed();
    final call = _activeCall;
    if (enabled && call?.isVideo != true) {
      throw StateError('Video can only be enabled in a video call.');
    }
    final stream = _localStream;
    if (stream == null) throw StateError('No local media stream is active.');
    final tracks = stream.getVideoTracks();
    if (enabled && tracks.isEmpty) {
      throw StateError('This call was created without a local camera track.');
    }
    for (final track in tracks) {
      track.enabled = enabled;
    }
    _localVideoEnabled = enabled;
    await _publishMediaStateIfActive();
    _emitLocal('localMediaStateChanged', {
      'isAudioEnabled': _localAudioEnabled,
      'isVideoEnabled': _localVideoEnabled,
    });
  }

  /// Switches the active camera in a video call. Returns false when the
  /// platform camera implementation cannot switch to the requested device.
  Future<bool> switchCamera({String? deviceId}) async {
    _ensureNotDisposed();
    final stream = _localStream;
    if (stream == null) throw StateError('No local media stream is active.');
    final tracks = stream.getVideoTracks();
    if (tracks.isEmpty) {
      throw StateError('This call has no active camera track.');
    }
    return Helper.switchCamera(tracks.first, deviceId, stream);
  }

  /// Routes call audio through the device speaker on Android/iOS.
  /// Other platforms use their normal audio-output routing behavior.
  Future<void> setSpeakerphoneEnabled(bool enabled) async {
    _ensureNotDisposed();
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      throw UnsupportedError(
        'Speakerphone routing through Helper is supported only on Android and iOS.',
      );
    }
    await Helper.setSpeakerphoneOn(enabled);
    _emitLocal('speakerphoneChanged', {'enabled': enabled});
  }

  /// Refreshes the current participant and call state from the REST API.
  Future<MebablCallSession> refreshActiveCall() async {
    final id = _resolveCallId(null);
    final updated = await calls.getCall(callId: id);
    _activeCall = updated;
    if (updated.isFinished) {
      await _finishLocalCall();
    } else if (updated.isActive) {
      await _syncJoinedParticipants(updated);
      await _publishMediaStateIfActive();
      _startQualityReportingIfActive();
    }
    return updated;
  }

  /// Sends the latest WebRTC statistics to the backend. This is also invoked
  /// automatically every 15 seconds while the call is active.
  Future<void> reportCallQuality() async {
    final call = _activeCall;
    if (call == null || !call.isActive || _peerConnections.isEmpty) return;

    final roundTrips = <double>[];
    final jitters = <double>[];
    var packetsReceivedDelta = 0.0;
    var packetsLostDelta = 0.0;

    for (final entry in _peerConnections.entries) {
      final remoteAccountId = entry.key;
      final reports = await entry.value.getStats();
      final selectedPairIds = <String>{};
      for (final report in reports.where((item) => item.type == 'transport')) {
        final values = Map<String, dynamic>.from(report.values);
        final selectedPairId = values['selectedCandidatePairId']?.toString();
        if (selectedPairId != null && selectedPairId.isNotEmpty) {
          selectedPairIds.add(selectedPairId);
        }
      }

      for (final report in reports) {
        final values = Map<String, dynamic>.from(report.values);
        if (report.type == 'candidate-pair') {
          final state = values['state']?.toString().toLowerCase();
          final selected =
              selectedPairIds.contains(report.id) ||
              values['selected'] == true ||
              (selectedPairIds.isEmpty &&
                  values['nominated'] == true &&
                  state == 'succeeded');
          final rttSeconds = _number(values['currentRoundTripTime']);
          if (selected && rttSeconds != null && rttSeconds >= 0) {
            roundTrips.add(rttSeconds * 1000);
          }
        } else if (report.type == 'inbound-rtp') {
          final jitterSeconds = _number(values['jitter']);
          if (jitterSeconds != null && jitterSeconds >= 0) {
            jitters.add(jitterSeconds * 1000);
          }
          final received = _number(values['packetsReceived']) ?? 0;
          final lost = _number(values['packetsLost']) ?? 0;
          final counterKey = '$remoteAccountId:${report.id}';
          final previous = _previousInboundPacketCounts[counterKey];
          if (previous != null &&
              received >= previous.received &&
              lost >= previous.lost) {
            packetsReceivedDelta += received - previous.received;
            packetsLostDelta += lost - previous.lost;
          }
          _previousInboundPacketCounts[counterKey] = _PacketCounters(
            received: received,
            lost: lost,
          );
        }
      }
    }

    if (roundTrips.isEmpty &&
        jitters.isEmpty &&
        packetsReceivedDelta == 0 &&
        packetsLostDelta == 0) {
      return;
    }
    final rtt = roundTrips.isEmpty ? 0.0 : _average(roundTrips);
    final jitter = jitters.isEmpty ? 0.0 : _average(jitters);
    final totalPackets = packetsReceivedDelta + packetsLostDelta;
    final loss = totalPackets <= 0
        ? 0.0
        : (packetsLostDelta / totalPackets) * 100;

    await realtime.invokeServerMethod(
      'ReportCallQuality',
      arguments: [call.id, rtt, jitter, loss.clamp(0.0, 100.0)],
    );
  }

  /// Releases local media and peer connections. This does not implicitly end
  /// the server call; call [endCall], [leaveCall] or [cancelCall] first when
  /// the user is intentionally leaving a call.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _qualityTimer?.cancel();
    await _realtimeSubscription?.cancel();
    await _realtimeErrorSubscription?.cancel();
    await _releaseMediaAndPeers();
    await _events.close();
    await _errors.close();
  }

  void _attachRealtimeListeners() {
    _realtimeSubscription ??= realtime.events.listen(
      (event) => unawaited(_handleRealtimeEvent(event)),
      onError: _addError,
    );
    _realtimeErrorSubscription ??= realtime.errors.listen(_addError);
  }

  Future<void> _handleRealtimeEvent(MebablChatRealtimeEvent event) async {
    const callEvents = {
      'incomingCall',
      'callParticipantJoined',
      'callInvitationExpired',
      'callParticipantDeclined',
      'callEnded',
      'callSignal',
      'callParticipantLeft',
      'callMediaStateChanged',
    };
    if (event.eventName == 'connectionReconnected') {
      try {
        await _rejoinActiveCallGroup();
      } catch (error) {
        _addError(error);
      }
      return;
    }
    if (!callEvents.contains(event.eventName)) return;

    final callEvent = MebablCallEvent(
      eventName: event.eventName,
      data: event.data,
    );
    if (!_events.isClosed) _events.add(callEvent);

    final incomingId = callEvent.callId;
    switch (event.eventName) {
      case 'incomingCall': {
        // The initial invitation is delivered directly to the Account's live
        // connections. Join the shared Project conversation group immediately
        // so expiry/decline/end events are received even before AcceptCall.
        final conversationId = callEvent.conversationId;
        if (conversationId != null) {
          try {
            await realtime.joinConversation(conversationId);
          } catch (error) {
            _addError(error);
          }
        }
        break;
      }
      case 'callParticipantJoined':
        if (incomingId != null && _sameGuid(incomingId, _activeCallId)) {
          try {
            await refreshActiveCall();
          } catch (error) {
            _addError(error);
          }
        }
        break;
      case 'callSignal':
        try {
          await _handleSignal(event.data);
        } catch (error) {
          _addError(error);
        }
        break;
      case 'callParticipantLeft':
        if (incomingId != null && _sameGuid(incomingId, _activeCallId)) {
          final accountId = event.data['accountId']?.toString();
          if (accountId != null) await _closePeer(accountId);
        }
        break;
      case 'callInvitationExpired':
        // A single invitee timing out must not tear down an active group call.
        // The backend emits callEnded separately when the whole session ends.
        break;
      case 'callEnded':
        if (incomingId != null && _sameGuid(incomingId, _activeCallId)) {
          await _finishLocalCall();
        }
        break;
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> data) async {
    final callId = data['callId']?.toString();
    if (callId == null || !_sameGuid(callId, _activeCallId)) return;
    final rawRemoteAccountId = data['fromAccountId']?.toString();
    if (rawRemoteAccountId == null) return;
    final remoteAccountId = _requireGuid(
      rawRemoteAccountId,
      'fromAccountId',
    ).toLowerCase();
    final toAccountId = data['toAccountId']?.toString();
    if (toAccountId != null && !_sameGuid(toAccountId, currentAccountId)) return;
    final signalType = data['signalType']?.toString().toLowerCase();
    final rawPayload = data['payload'];
    if (signalType == null || rawPayload is! String) {
      throw const FormatException('The call signaling payload is incomplete.');
    }
    final payloadValue = jsonDecode(rawPayload);
    if (payloadValue is! Map) {
      throw const FormatException(
        'The call signaling payload must be a JSON object.',
      );
    }
    final payload = Map<String, dynamic>.from(payloadValue);
    final connection = await _ensurePeerConnection(remoteAccountId);

    switch (signalType) {
      case 'offer':
        final sdp = payload['sdp']?.toString();
        final type = payload['type']?.toString();
        if (sdp == null || type == null) {
          throw const FormatException('The SDP offer is missing type or sdp.');
        }
        await connection.setRemoteDescription(RTCSessionDescription(sdp, type));
        await _flushPendingCandidates(remoteAccountId, connection);
        final answer = await connection.createAnswer();
        await connection.setLocalDescription(answer);
        await _sendSignal(
          callId: callId,
          remoteAccountId: remoteAccountId,
          type: 'answer',
          payload: jsonEncode(answer.toMap()),
        );
        break;
      case 'answer':
        final sdp = payload['sdp']?.toString();
        final type = payload['type']?.toString();
        if (sdp == null || type == null) {
          throw const FormatException('The SDP answer is missing type or sdp.');
        }
        await connection.setRemoteDescription(RTCSessionDescription(sdp, type));
        await _flushPendingCandidates(remoteAccountId, connection);
        break;
      case 'ice-candidate':
        final candidateText = payload['candidate']?.toString();
        if (candidateText == null || candidateText.isEmpty) return;
        final lineValue = payload['sdpMLineIndex'];
        final lineIndex = lineValue is num
            ? lineValue.toInt()
            : int.tryParse(lineValue?.toString() ?? '');
        final candidate = RTCIceCandidate(
          candidateText,
          payload['sdpMid']?.toString(),
          lineIndex,
        );
        final remoteDescription = await connection.getRemoteDescription();
        if (remoteDescription == null) {
          _pendingCandidates.putIfAbsent(remoteAccountId, () => []).add(candidate);
        } else {
          await connection.addCandidate(candidate);
        }
        break;
      default:
        throw FormatException('Unsupported call signaling type: $signalType');
    }
  }

  Future<RTCPeerConnection> _ensurePeerConnection(String remoteAccountId) async {
    final normalizedId = _requireGuid(
      remoteAccountId,
      'remoteAccountId',
    ).toLowerCase();
    final existing = _peerConnections[normalizedId];
    if (existing != null) return existing;
    final pending = _pendingPeerConnections[normalizedId];
    if (pending != null) return pending;

    final future = _createPeerConnection(normalizedId);
    _pendingPeerConnections[normalizedId] = future;
    try {
      return await future;
    } finally {
      if (identical(_pendingPeerConnections[normalizedId], future)) {
        _pendingPeerConnections.remove(normalizedId);
      }
    }
  }

  Future<RTCPeerConnection> _createPeerConnection(String remoteAccountId) async {
    final local = _localStream;
    if (local == null) {
      throw StateError('Local media must be ready before signaling.');
    }
    final generation = _lifecycleGeneration;
    final peerGeneration = _peerGenerations[remoteAccountId] ?? 0;

    final connection = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      'iceCandidatePoolSize': 2,
    }, {});
    // Creating a native peer connection is asynchronous. A call may end (or
    // the client may dispose) while the platform plugin is still creating it.
    // Do not register an orphaned connection against a later call lifecycle.
    if (_disposed ||
        generation != _lifecycleGeneration ||
        peerGeneration != (_peerGenerations[remoteAccountId] ?? 0) ||
        !identical(local, _localStream) ||
        _activeCallId == null) {
      try {
        await connection.close();
        await connection.dispose();
      } catch (cleanupError) {
        _addError(cleanupError);
      }
      throw StateError(
        'The call ended while a peer connection was being created.',
      );
    }
    _peerConnections[remoteAccountId] = connection;
    try {
      for (final track in local.getTracks()) {
        await connection.addTrack(track, local);
      }
    } catch (_) {
      _peerConnections.remove(remoteAccountId);
      try {
        await connection.close();
        await connection.dispose();
      } catch (cleanupError) {
        _addError(cleanupError);
      }
      rethrow;
    }

    connection.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      final callId = _activeCallId;
      if (callId == null) return;
      unawaited(
        _sendSignal(
          callId: callId,
          remoteAccountId: remoteAccountId,
          type: 'ice-candidate',
          payload: jsonEncode(candidate.toMap()),
        ),
      );
    };

    connection.onTrack = (event) {
      unawaited(_attachRemoteTrack(remoteAccountId, event));
    };

    connection.onConnectionState = (state) {
      _emitLocal('peerConnectionStateChanged', {
        'accountId': remoteAccountId,
        'state': state.toString(),
      });
    };

    connection.onIceConnectionState = (state) {
      _emitLocal('iceConnectionStateChanged', {
        'accountId': remoteAccountId,
        'state': state.toString(),
      });
    };

    return connection;
  }

  Future<void> _attachRemoteTrack(
    String remoteAccountId,
    RTCTrackEvent event,
  ) async {
    try {
      MediaStream stream;
      if (event.streams.isNotEmpty) {
        stream = event.streams.first;
        final previous = _remoteStreams[remoteAccountId];
        _remoteStreams[remoteAccountId] = stream;
        if (previous != null &&
            !identical(previous, stream) &&
            previous.id != stream.id) {
          await previous.dispose();
        }
      } else {
        // Unified Plan permits streamless tracks. Keep a stable per-peer stream
        // so Flutter UI can still render audio/video when the SDP has no msid.
        stream =
            _remoteStreams[remoteAccountId] ??
            await createLocalMediaStream('remote-$remoteAccountId');
        _remoteStreams[remoteAccountId] = stream;
        if (!stream.getTracks().any((track) => track.id == event.track.id)) {
          await stream.addTrack(event.track);
        }
      }
      _emitLocal('remoteStreamAdded', {
        'accountId': remoteAccountId,
        'streamId': stream.id,
      });
    } catch (error) {
      _addError(error);
    }
  }

  Future<void> _rejoinActiveCallGroup() async {
    final callId = _activeCallId;
    if (callId == null || !realtime.isConnected) return;

    late final MebablCallSession call;
    try {
      // The client may have missed participant-joined/ended events while its
      // transport was offline. Refresh authoritative server state before
      // restoring the SignalR call group or recreating peer negotiations.
      call = await calls.getCall(callId: callId);
      _activeCall = call;
    } catch (error) {
      _addError(error);
      return;
    }

    if (call.isFinished) {
      await _finishLocalCall();
      _emitLocal('callEndedWhileDisconnected', {'callId': callId});
      return;
    }

    final localParticipant = call.participantFor(currentAccountId);
    if ((!call.isActive && !call.isRinging) ||
        localParticipant?.isJoined != true) {
      return;
    }

    await realtime.invokeServerMethod('RejoinCall', arguments: [callId]);
    // Peer connections may have gone stale while SignalR was disconnected.
    // Rebuild only peer transports and preserve the local camera/microphone.
    await _resetPeerConnections();
    _emitLocal('callReconnected', {'callId': callId});
    if (call.isActive) {
      await _syncJoinedParticipants(call);
      await _publishMediaStateIfActive();
      _startQualityReportingIfActive();
    }
  }

  Future<void> _syncJoinedParticipants(MebablCallSession call) async {
    if (!call.isActive) return;
    for (final participant in call.participants.where((p) => p.isJoined)) {
      if (participant.accountId.toLowerCase() == currentAccountId.toLowerCase()) {
        continue;
      }
      final remoteAccountId = participant.accountId.toLowerCase();
      final connection = await _ensurePeerConnection(remoteAccountId);

      // Deterministic offer ownership prevents simultaneous-offer glare in a
      // mesh call: the lexicographically lower account ID always creates offers.
      if (currentAccountId.toLowerCase().compareTo(remoteAccountId.toLowerCase()) < 0 &&
          !_offersCreated.contains(remoteAccountId) &&
          !_offersInProgress.contains(remoteAccountId)) {
        _offersInProgress.add(remoteAccountId);
        try {
          final offer = await connection.createOffer({
            'offerToReceiveAudio': 1,
            'offerToReceiveVideo': call.isVideo ? 1 : 0,
          });
          await connection.setLocalDescription(offer);
          await _sendSignal(
            callId: call.id,
            remoteAccountId: remoteAccountId,
            type: 'offer',
            payload: jsonEncode(offer.toMap()),
          );
          _offersCreated.add(remoteAccountId);
        } finally {
          _offersInProgress.remove(remoteAccountId);
        }
      }
    }
  }

  Future<void> _sendSignal({
    required String callId,
    required String remoteAccountId,
    required String type,
    required String payload,
  }) async {
    try {
      await realtime.invokeServerMethod(
        'RelayCallSignal',
        arguments: [callId, remoteAccountId, type, payload],
      );
    } catch (error) {
      _addError(error);
    }
  }

  Future<void> _flushPendingCandidates(
    String remoteAccountId,
    RTCPeerConnection connection,
  ) async {
    final pending = _pendingCandidates.remove(remoteAccountId);
    if (pending == null) return;
    for (final candidate in pending) {
      await connection.addCandidate(candidate);
    }
  }

  Future<void> _prepareLocalMedia(String callType) async {
    final needsVideo = callType == 'video';
    final current = _localStream;
    if (current != null) {
      if (!needsVideo || current.getVideoTracks().isNotEmpty) return;
      await _releaseMediaAndPeers();
    }

    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': needsVideo
          ? {
              'facingMode': 'user',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 24, 'max': 30},
            }
          : false,
    });
    _localStream = stream;
    _localAudioEnabled = true;
    _localVideoEnabled = needsVideo;
  }

  Future<void> _publishMediaStateIfActive() async {
    final call = _activeCall;
    if (call == null || !call.isActive) return;
    await realtime.invokeServerMethod(
      'UpdateCallMediaState',
      arguments: [call.id, _localAudioEnabled, _localVideoEnabled],
    );
  }

  void _startQualityReportingIfActive() {
    if (_activeCall?.isActive != true || _qualityTimer != null) return;
    _qualityTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(reportCallQuality().catchError(_addError));
    });
  }

  Future<void> _finishLocalCall() async {
    _qualityTimer?.cancel();
    _qualityTimer = null;
    _activeCall = null;
    _activeCallId = null;
    await _releaseMediaAndPeers();
  }

  Future<void> _resetPeerConnections() async {
    // Invalidate peer creations that have not returned from the native plugin.
    _lifecycleGeneration++;
    final connections = _peerConnections.values.toList(growable: false);
    _peerConnections.clear();
    _pendingPeerConnections.clear();
    _peerGenerations.updateAll((_, generation) => generation + 1);
    _offersCreated.clear();
    _offersInProgress.clear();
    _pendingCandidates.clear();
    _previousInboundPacketCounts.clear();
    final remoteStreams = _remoteStreams.values.toSet().toList(growable: false);
    _remoteStreams.clear();

    for (final connection in connections) {
      try {
        await connection.close();
        await connection.dispose();
      } catch (error) {
        _addError(error);
      }
    }

    for (final remote in remoteStreams) {
      try {
        await remote.dispose();
      } catch (error) {
        _addError(error);
      }
    }
  }

  Future<void> _releaseMediaAndPeers() async {
    _qualityTimer?.cancel();
    _qualityTimer = null;
    await _resetPeerConnections();

    final local = _localStream;
    _localStream = null;
    if (local != null) {
      for (final track in local.getTracks()) {
        try {
          await track.stop();
        } catch (error) {
          _addError(error);
        }
      }
      try {
        await local.dispose();
      } catch (error) {
        _addError(error);
      }
    }
  }

  Future<void> _closePeer(String remoteAccountId) async {
    String? matchingKey;
    for (final peerKey in _peerConnections.keys) {
      if (peerKey.toLowerCase() == remoteAccountId.toLowerCase()) {
        matchingKey = peerKey;
        break;
      }
    }
    final key = (matchingKey ?? remoteAccountId).toLowerCase();
    _peerGenerations[key] = (_peerGenerations[key] ?? 0) + 1;
    _pendingPeerConnections.remove(key);
    final connection = _peerConnections.remove(key);
    _pendingCandidates.remove(key);
    _offersCreated.remove(key);
    _previousInboundPacketCounts.removeWhere(
      (counterKey, _) => counterKey.startsWith('$key:'),
    );
    if (connection != null) {
      try {
        await connection.close();
        await connection.dispose();
      } catch (error) {
        _addError(error);
      }
    }
    final remote = _remoteStreams.remove(key);
    if (remote != null) {
      try {
        await remote.dispose();
      } catch (error) {
        _addError(error);
      }
    }
    _emitLocal('remoteStreamRemoved', {'accountId': remoteAccountId});
  }

  void _emitLocal(String eventName, Map<String, dynamic> data) {
    if (_events.isClosed) return;
    _events.add(MebablCallEvent(eventName: eventName, data: data));
  }

  void _addError(Object error) {
    if (!_errors.isClosed) _errors.add(error);
  }

  void _ensureCanStartCall() {
    _ensureNotDisposed();
    if (_activeCall != null || _activeCallId != null) {
      throw StateError('A call is already active in this client.');
    }
  }

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('MebablCallClient has been disposed.');
  }

  String _resolveCallId(String? callId) {
    final activeId = _activeCallId ?? _activeCall?.id;
    if (callId == null) {
      if (activeId == null) throw StateError('There is no active call.');
      return _requireGuid(activeId, 'callId');
    }

    final requestedId = _requireGuid(callId, 'callId');
    if (activeId != null && !_sameGuid(requestedId, activeId)) {
      throw StateError(
        'The supplied call ID does not match the call managed by this client.',
      );
    }
    return requestedId;
  }

  String _readGuidResult(Object? result, String operation) {
    final value = result is String ? result : result?.toString();
    if (value == null || !_guidPattern.hasMatch(value.trim())) {
      throw FormatException('$operation did not return a valid call ID.');
    }
    return value.trim();
  }

  String _requireGuid(String value, String name) {
    final normalized = value.trim();
    if (!_guidPattern.hasMatch(normalized)) {
      throw ArgumentError.value(value, name, 'A valid GUID is required.');
    }
    return normalized;
  }

  bool _sameGuid(String? left, String? right) =>
      left != null &&
      right != null &&
      left.toLowerCase() == right.toLowerCase();

  String _normalizeCallType(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized != 'audio' && normalized != 'video') {
      throw ArgumentError.value(
        value,
        'callType',
        'Call type must be audio or video.',
      );
    }
    return normalized;
  }

  double? _number(Object? value) => value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '');

  double _average(List<double> values) =>
      values.reduce((left, right) => left + right) / values.length;

  static final RegExp _guidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
}

class _PacketCounters {
  final double received;
  final double lost;

  const _PacketCounters({required this.received, required this.lost});
}
