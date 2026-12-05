import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart';
// ignore: implementation_imports
import 'package:livekit_client/src/managers/broadcast_manager.dart' show BroadcastManager;
import 'package:material_ui/material_ui.dart' show BuildContext;
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models.dart';
import '../services/android_call_service.dart';
import '../services/settings.dart';
import 'app_state.dart';

enum CallStatus { idle, connecting, connected, reconnecting }

/// Um "quadro" na grade da chamada: a câmera/avatar de alguém ou a tela compartilhada.
class CallTile {
  final Participant participant;
  final bool isScreen;
  const CallTile(this.participant, this.isScreen);
  String get key => '${participant.identity}:${isScreen ? 'screen' : 'cam'}';
  bool get isLocal => participant is LocalParticipant;

  VideoTrack? get videoTrack {
    final pubs = participant.videoTrackPublications.where(
      (p) => isScreen ? p.source == TrackSource.screenShareVideo : p.source == TrackSource.camera,
    );
    for (final p in pubs) {
      if (p.muted) continue;
      final t = p.track;
      if (t is VideoTrack) {
        if (p is RemoteTrackPublication && !p.subscribed) continue;
        return t;
      }
    }
    return null;
  }
}

class ScreenPreset {
  final String id;
  final String label;
  final VideoParameters params;
  const ScreenPreset(this.id, this.label, this.params);
}

const screenPresets = <ScreenPreset>[
  ScreenPreset('p720_30', '720p • 30 fps', VideoParameters(dimensions: VideoDimensionsPresets.h720_169, encoding: VideoEncoding(maxBitrate: 2500000, maxFramerate: 30))),
  ScreenPreset('p1080_30', '1080p • 30 fps (recomendado)', VideoParameters(dimensions: VideoDimensionsPresets.h1080_169, encoding: VideoEncoding(maxBitrate: 5000000, maxFramerate: 30))),
  ScreenPreset('p1080_60', '1080p • 60 fps (jogos)', VideoParameters(dimensions: VideoDimensionsPresets.h1080_169, encoding: VideoEncoding(maxBitrate: 8000000, maxFramerate: 60))),
  ScreenPreset('p1440_30', '1440p • 30 fps', VideoParameters(dimensions: VideoDimensionsPresets.h1440_169, encoding: VideoEncoding(maxBitrate: 8000000, maxFramerate: 30))),
  ScreenPreset('p1440_60', '1440p • 60 fps', VideoParameters(dimensions: VideoDimensionsPresets.h1440_169, encoding: VideoEncoding(maxBitrate: 12000000, maxFramerate: 60))),
  ScreenPreset('p2160_30', '4K • 30 fps', VideoParameters(dimensions: VideoDimensionsPresets.h2160_169, encoding: VideoEncoding(maxBitrate: 15000000, maxFramerate: 30))),
];

class CallController extends ChangeNotifier {
  final AppState app;
  final AppSettings settings;

  CallController(this.app, this.settings) {
    app.onCallEvent = _onServerEvent;
    app.onRealtimeReady = _announce;
    muted = settings.selfMuted;
    deafened = settings.selfDeafened;
  }

  Room? room;
  EventsListener<RoomEvent>? _listener;
  String? channelId;
  CallStatus status = CallStatus.idle;
  String? error;
  String? notice;
  bool muted = false;
  bool deafened = false;
  bool camera = false;
  bool screen = false;
  bool speakerOn = true;
  CameraPosition cameraPosition = CameraPosition.front;
  DateTime? connectedAt;

  /// Chamada privada esperando a outra pessoa atender.
  bool outgoingRinging = false;

  /// Quadro em destaque (ex.: uma tela compartilhada).
  String? focusedKey;

  bool _hadRemote = false;
  Timer? _aloneTimer;

  bool get inCall => channelId != null;
  Channel? get channel => app.channelById(channelId);
  bool get isDmCall => channel?.isDm ?? false;

  ScreenPreset get screenPreset => screenPresets.firstWhere((p) => p.id == settings.screenQuality, orElse: () => screenPresets[1]);

  VideoParameters get cameraParams => switch (settings.cameraQuality) {
        360 => VideoParametersPresets.h360_169,
        540 => VideoParametersPresets.h540_169,
        1080 => VideoParametersPresets.h1080_169,
        _ => VideoParametersPresets.h720_169,
      };

  bool get musicMode => settings.micMode == 'music';

  AudioCaptureOptions audioCaptureOptions() {
    final music = musicMode;
    return AudioCaptureOptions(
      deviceId: settings.audioInputId,
      noiseSuppression: !music && settings.noiseSuppression,
      voiceIsolation: !music && settings.noiseSuppression,
      echoCancellation: settings.echoCancellation,
      autoGainControl: !music && settings.autoGain,
      highPassFilter: !music,
      typingNoiseDetection: !music && settings.noiseSuppression,
    );
  }

  CameraCaptureOptions cameraCaptureOptions() => CameraCaptureOptions(
        cameraPosition: cameraPosition,
        deviceId: lkPlatformIsMobile() ? null : settings.videoInputId,
        params: cameraParams,
      );

  // O som do sistema junto com a tela só existe no navegador (o WebRTC nativo não captura).
  bool get _screenAudio => kIsWeb && settings.screenAudio;

  ScreenShareCaptureOptions screenCaptureOptions({String? sourceId}) => ScreenShareCaptureOptions(
        sourceId: sourceId,
        useiOSBroadcastExtension: true,
        captureScreenAudio: _screenAudio,
        maxFrameRate: screenPreset.params.encoding!.maxFramerate.toDouble(),
        params: screenPreset.params,
      );

  VideoPublishOptions videoPublishOptions() => VideoPublishOptions(
        videoCodec: settings.videoCodec,
        simulcast: true,
        videoEncoding: cameraParams.encoding,
        screenShareEncoding: screenPreset.params.encoding,
        screenShareSimulcastLayers: const [VideoParametersPresets.screenShareH720FPS15],
      );

  RoomOptions _roomOptions() => RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultAudioCaptureOptions: audioCaptureOptions(),
        defaultCameraCaptureOptions: cameraCaptureOptions(),
        defaultScreenShareCaptureOptions: screenCaptureOptions(),
        defaultAudioPublishOptions: AudioPublishOptions(
          encoding: musicMode ? AudioEncoding.presetMusicHighQualityStereo : const AudioEncoding(maxBitrate: 64000),
          dtx: !musicMode,
          red: true,
        ),
        defaultVideoPublishOptions: videoPublishOptions(),
        defaultAudioOutputOptions: AudioOutputOptions(deviceId: lkPlatformIsMobile() ? null : settings.audioOutputId),
      );

  // ---------------------------------------------------------------------------
  // Entrar / sair
  // ---------------------------------------------------------------------------
  Future<void> join(String channelId, {bool video = false, bool ring = false}) async {
    if (this.channelId == channelId && room != null) return;
    if (inCall) await leave(silent: true);
    error = null;
    notice = null;
    this.channelId = channelId;
    status = CallStatus.connecting;
    focusedKey = null;
    _hadRemote = false;
    notifyListeners();

    try {
      await _ensurePermissions(video: video);
      final res = await app.api!.post('/api/voice/token', {'channelId': channelId}) as Map<String, dynamic>;
      if (this.channelId != channelId) return; // saiu enquanto conectava
      final r = Room(roomOptions: _roomOptions());
      room = r;
      _listen(r);
      await r.connect(res['url'] as String, res['token'] as String);
      if (this.channelId != channelId) {
        await r.disconnect();
        return;
      }
      status = CallStatus.connected;
      connectedAt = DateTime.now();
      notifyListeners();

      try {
        await r.localParticipant?.setMicrophoneEnabled(true, audioCaptureOptions: audioCaptureOptions());
        if (muted) await r.localParticipant?.setMicrophoneEnabled(false);
      } catch (e) {
        notice = 'Não foi possível usar o microfone. Verifique as permissões.';
      }
      if (video) {
        try {
          await r.localParticipant?.setCameraEnabled(true, cameraCaptureOptions: cameraCaptureOptions());
          camera = true;
        } catch (e) {
          notice = 'Não foi possível ligar a câmera.';
        }
      }
      if (lkPlatformIsMobile()) {
        speakerOn = video || !isDmCall;
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(speakerOn);
        } catch (_) {}
      }
      _applyDeafen();
      _announce();
      unawaited(_syncService());
      if (ring && isDmCall) {
        outgoingRinging = true;
        app.send('call.ring', {'channelId': channelId, 'video': video});
        if (r.remoteParticipants.isEmpty) {
          app.sounds.startRing(outgoing: true);
        } else {
          outgoingRinging = false;
        }
      }
      app.sounds.join();
      unawaited(WakelockPlus.enable().catchError((_) {}));
      notifyListeners();
    } catch (e) {
      final msg = e.toString();
      error = msg.contains('Sem conexão') || msg.contains('ApiException')
          ? msg
          : 'Não foi possível entrar na chamada. Verifique se o servidor de chamadas (LiveKit) está ligado e se as portas estão liberadas.';
      debugPrint('Erro ao entrar na chamada: $e');
      await leave(silent: true, keepError: true);
    }
  }

  Future<void> _ensurePermissions({required bool video}) async {
    // No iPhone/Mac/PC o próprio sistema pergunta ao abrir microfone/câmera.
    if (kIsWeb || !lkPlatformIs(PlatformType.android)) return;
    await [
      Permission.microphone,
      if (video) Permission.camera,
      Permission.bluetoothConnect,
      Permission.notification,
    ].request();
  }

  Future<void> leave({bool silent = false, bool keepError = false}) async {
    final r = room;
    final wasIn = channelId != null && status == CallStatus.connected;
    _aloneTimer?.cancel();
    if (outgoingRinging && channelId != null) app.send('call.cancel', {'channelId': channelId!});
    outgoingRinging = false;
    app.sounds.stopRing();
    if (channelId != null) app.send('voice.leave', {});
    channelId = null;
    room = null;
    status = CallStatus.idle;
    camera = false;
    screen = false;
    focusedKey = null;
    connectedAt = null;
    if (!keepError) error = null;
    await _listener?.dispose();
    _listener = null;
    notifyListeners();
    if (r != null) {
      try {
        await r.disconnect();
      } catch (_) {}
      try {
        await r.dispose();
      } catch (_) {}
    }
    await AndroidCallService.stop();
    unawaited(WakelockPlus.disable().catchError((_) {}));
    if (wasIn && !silent) app.sounds.leave();
  }

  /// Conta ao servidor o estado atual (para os outros verem ícones de mudo, câmera etc.).
  void _announce() {
    if (channelId == null || status == CallStatus.idle || status == CallStatus.connecting && room == null) return;
    app.send('voice.join', _voicePayload()..['channelId'] = channelId);
  }

  Map<String, dynamic> _voicePayload() => {
        'muted': muted,
        'deafened': deafened,
        'video': camera,
        'screen': screen,
      };

  void _pushState() {
    if (channelId == null) return;
    app.send('voice.update', _voicePayload());
  }

  // ---------------------------------------------------------------------------
  // Controles
  // ---------------------------------------------------------------------------
  Future<void> toggleMute() async {
    muted = !muted;
    if (!muted && deafened) {
      deafened = false;
      settings.selfDeafened = false;
      _applyDeafen();
    }
    settings.selfMuted = muted;
    muted ? app.sounds.mute() : app.sounds.unmute();
    notifyListeners();
    final lp = room?.localParticipant;
    if (lp != null) {
      try {
        await lp.setMicrophoneEnabled(!muted, audioCaptureOptions: audioCaptureOptions());
      } catch (e) {
        notice = 'Não foi possível usar o microfone.';
      }
    }
    _pushState();
    notifyListeners();
  }

  Future<void> toggleDeafen() async {
    deafened = !deafened;
    settings.selfDeafened = deafened;
    // Como no padrão dos apps de voz: ensurdecer também muta.
    if (deafened && !muted) {
      muted = true;
      await room?.localParticipant?.setMicrophoneEnabled(false);
    } else if (!deafened && muted && !settings.selfMuted) {
      muted = false;
      try {
        await room?.localParticipant?.setMicrophoneEnabled(true, audioCaptureOptions: audioCaptureOptions());
      } catch (_) {}
    }
    deafened ? app.sounds.mute() : app.sounds.unmute();
    _applyDeafen();
    _pushState();
    notifyListeners();
  }

  void _applyDeafen() {
    final r = room;
    if (r == null) return;
    for (final p in r.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        deafened ? pub.disable() : pub.enable();
      }
    }
  }

  Future<void> toggleCamera() async {
    final lp = room?.localParticipant;
    if (lp == null) return;
    try {
      if (!camera) await _ensurePermissions(video: true);
      await lp.setCameraEnabled(!camera, cameraCaptureOptions: cameraCaptureOptions());
      camera = !camera;
      unawaited(_syncService());
    } catch (e) {
      notice = 'Não foi possível ligar a câmera: verifique se ela está conectada e liberada.';
    }
    _pushState();
    notifyListeners();
  }

  Future<void> flipCamera() async {
    final pub = room?.localParticipant?.videoTrackPublications.where((p) => p.source == TrackSource.camera).firstOrNull;
    final track = pub?.track;
    if (track == null) return;
    try {
      final next = cameraPosition.switched();
      await track.setCameraPosition(next);
      cameraPosition = next;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> toggleSpeaker() async {
    speakerOn = !speakerOn;
    try {
      await AudioManager.instance.setSpeakerOutputPreferred(speakerOn);
    } catch (_) {}
    notifyListeners();
  }

  /// Liga/desliga o compartilhamento de tela. No PC, [pickSource] mostra a escolha de tela/janela.
  Future<void> toggleScreen(BuildContext context, Future<rtc.DesktopCapturerSource?> Function() pickSource) async {
    final lp = room?.localParticipant;
    if (lp == null) return;
    final ios = !kIsWeb && lkPlatformIs(PlatformType.iOS);
    if (screen) {
      if (ios) await BroadcastManager().requestStop();
      await lp.setScreenShareEnabled(false);
      screen = false;
      await _syncService();
      _pushState();
      notifyListeners();
      return;
    }
    try {
      if (!kIsWeb && lkPlatformIsDesktop()) {
        final source = await pickSource();
        if (source == null) return;
        final track = await LocalVideoTrack.createScreenShareTrack(screenCaptureOptions(sourceId: source.id));
        await lp.publishVideoTrack(track, publishOptions: videoPublishOptions());
      } else if (!kIsWeb && lkPlatformIs(PlatformType.android)) {
        final ok = await rtc.Helper.requestCapturePermission();
        if (!ok) return;
        // O Android exige o serviço com tipo "mediaProjection" rodando antes de capturar.
        await AndroidCallService.update(camera: camera, screen: true, text: 'Compartilhando sua tela');
        await lp.setScreenShareEnabled(true, captureScreenAudio: _screenAudio, screenShareCaptureOptions: screenCaptureOptions());
      } else {
        await lp.setScreenShareEnabled(true, captureScreenAudio: _screenAudio, screenShareCaptureOptions: screenCaptureOptions());
      }
      // No iPhone o sistema mostra a escolha "Iniciar transmissão"; a tela só é publicada
      // quando a pessoa confirma (o evento LocalTrackPublished marca screen = true).
      screen = lp.isScreenShareEnabled();
    } catch (e) {
      debugPrint('Erro ao compartilhar tela: $e');
      notice = 'Não foi possível compartilhar a tela.';
      screen = false;
      await _syncService();
    }
    _pushState();
    notifyListeners();
  }

  /// Mantém o serviço do Android (notificação "Em chamada") de acordo com o que está ligado.
  Future<void> _syncService() async {
    if (!inCall) return;
    final c = channel;
    final where = c == null ? '' : (c.isDm ? ' com ${c.recipient?.displayName ?? ''}' : ' em ${c.name}');
    await AndroidCallService.update(
      camera: camera,
      screen: screen,
      text: screen ? 'Compartilhando sua tela$where' : 'Em chamada$where',
    );
  }

  Future<void> setInputDevice(MediaDevice d) async {
    settings.audioInputId = d.deviceId;
    await room?.setAudioInputDevice(d);
    notifyListeners();
  }

  Future<void> setOutputDevice(MediaDevice d) async {
    settings.audioOutputId = d.deviceId;
    await room?.setAudioOutputDevice(d);
    notifyListeners();
  }

  Future<void> setVideoDevice(MediaDevice d) async {
    settings.videoInputId = d.deviceId;
    if (camera) await room?.setVideoInputDevice(d);
    notifyListeners();
  }

  /// Reaplica as opções do microfone (ex.: mudou supressão de ruído nas configurações).
  Future<void> reapplyMicSettings() async {
    final lp = room?.localParticipant;
    if (lp == null) return;
    final pub = lp.audioTrackPublications.firstOrNull;
    try {
      if (pub != null) await lp.removePublishedTrack(pub.sid);
      await lp.setMicrophoneEnabled(true, audioCaptureOptions: audioCaptureOptions());
      if (muted) await lp.setMicrophoneEnabled(false);
    } catch (e) {
      debugPrint('Erro ao reaplicar microfone: $e');
    }
  }

  double volumeOf(String userId) => settings.userVolume(userId);

  void setVolume(String userId, double v) {
    settings.setUserVolume(userId, v);
    final p = room?.remoteParticipants[userId];
    if (p != null) _applyVolume(p);
    notifyListeners();
  }

  void _applyVolume(RemoteParticipant p) {
    if (kIsWeb) return;
    final v = settings.userVolume(p.identity);
    for (final pub in p.audioTrackPublications) {
      final t = pub.track;
      if (t != null) {
        try {
          rtc.Helper.setVolume(v, t.mediaStreamTrack);
        } catch (_) {}
      }
    }
  }

  void focus(String? key) {
    focusedKey = focusedKey == key ? null : key;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Quadros
  // ---------------------------------------------------------------------------
  List<CallTile> get tiles {
    final r = room;
    if (r == null) return const [];
    final out = <CallTile>[];
    final lp = r.localParticipant;
    final remotes = r.remoteParticipants.values.toList()..sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    final all = <Participant>[?lp, ...remotes];
    for (final p in all) {
      final hasScreen = p.videoTrackPublications.any((pub) => pub.source == TrackSource.screenShareVideo);
      if (hasScreen) out.add(CallTile(p, true));
      out.add(CallTile(p, false));
    }
    return out;
  }

  int get participantCount => (room?.remoteParticipants.length ?? 0) + (room?.localParticipant != null ? 1 : 0);

  // ---------------------------------------------------------------------------
  // Eventos
  // ---------------------------------------------------------------------------
  void _listen(Room r) {
    _listener = r.createListener();
    _listener!
      ..on<RoomReconnectingEvent>((_) {
        status = CallStatus.reconnecting;
        notifyListeners();
      })
      ..on<RoomReconnectedEvent>((_) {
        status = CallStatus.connected;
        _applyDeafen();
        notifyListeners();
      })
      ..on<RoomDisconnectedEvent>((e) {
        if (room != r) return;
        if (e.reason == DisconnectReason.duplicateIdentity) {
          error = 'Você entrou nesta chamada em outro aparelho.';
        } else if (e.reason != DisconnectReason.clientInitiated) {
          error = 'A chamada caiu. Tente entrar de novo.';
        }
        leave(silent: true, keepError: true);
      })
      ..on<ParticipantConnectedEvent>((e) {
        _hadRemote = true;
        _aloneTimer?.cancel();
        if (outgoingRinging) {
          outgoingRinging = false;
          app.sounds.stopRing();
        }
        app.sounds.join();
        notifyListeners();
      })
      ..on<ParticipantDisconnectedEvent>((e) {
        app.sounds.leave();
        if (focusedKey?.startsWith('${e.participant.identity}:') ?? false) focusedKey = null;
        // Em chamada privada, se a outra pessoa saiu, encerra depois de alguns segundos.
        if (isDmCall && _hadRemote && (room?.remoteParticipants.isEmpty ?? true)) {
          _aloneTimer?.cancel();
          _aloneTimer = Timer(const Duration(seconds: 3), () {
            if (room == r && r.remoteParticipants.isEmpty) leave();
          });
        }
        notifyListeners();
      })
      ..on<TrackSubscribedEvent>((e) {
        if (e.track is RemoteAudioTrack) {
          if (deafened) e.publication.disable();
          _applyVolume(e.participant);
        }
        if (e.publication.source == TrackSource.screenShareVideo && focusedKey == null) {
          focusedKey = '${e.participant.identity}:screen';
        }
        notifyListeners();
      })
      ..on<TrackPublishedEvent>((e) {
        if (deafened && e.publication.kind == TrackType.AUDIO) e.publication.disable();
        notifyListeners();
      })
      ..on<LocalTrackUnpublishedEvent>((e) {
        if (e.publication.source == TrackSource.screenShareVideo && screen) {
          screen = false;
          _syncService();
          _pushState();
        }
        if (focusedKey == '${r.localParticipant?.identity}:screen') focusedKey = null;
        notifyListeners();
      })
      ..on<LocalTrackPublishedEvent>((e) {
        if (e.publication.source == TrackSource.screenShareVideo && !screen) {
          screen = true;
          _pushState();
        }
        notifyListeners();
      })
      ..on<TrackUnpublishedEvent>((e) {
        if (focusedKey == '${e.participant.identity}:screen' && e.publication.source == TrackSource.screenShareVideo) {
          focusedKey = null;
        }
        notifyListeners();
      })
      ..on<ActiveSpeakersChangedEvent>((_) => notifyListeners())
      ..on<TrackMutedEvent>((_) => notifyListeners())
      ..on<TrackUnmutedEvent>((_) => notifyListeners());
  }

  void _onServerEvent(String type, Map<String, dynamic> d) {
    if (d['channelId'] != channelId && type != 'voice.state') return;
    switch (type) {
      case 'call.accepted':
        outgoingRinging = false;
        app.sounds.stopRing();
        break;
      case 'call.declined':
        outgoingRinging = false;
        app.sounds.stopRing();
        notice = '${channel?.recipient?.displayName ?? 'A pessoa'} recusou a chamada.';
        if (room?.remoteParticipants.isEmpty ?? true) {
          Timer(const Duration(milliseconds: 1500), () {
            if (room?.remoteParticipants.isEmpty ?? true) leave();
          });
        }
        break;
      case 'call.end':
        if (outgoingRinging) {
          outgoingRinging = false;
          app.sounds.stopRing();
          if (d['reason'] == 'timeout' && (room?.remoteParticipants.isEmpty ?? true)) {
            notice = 'Ninguém atendeu.';
            leave();
          }
        }
        break;
      case 'voice.state':
        // O servidor nos tirou da voz (ex.: canal apagado ou expulso da sala)
        if (d['userId'] == app.me?.id && d['channelId'] == null && d['previousChannelId'] == channelId && inCall) {
          if (status == CallStatus.connected && app.channelById(channelId) == null) leave();
        }
        return;
    }
    notifyListeners();
  }

  void clearNotice() {
    notice = null;
    error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _aloneTimer?.cancel();
    _listener?.dispose();
    room?.disconnect();
    super.dispose();
  }
}
