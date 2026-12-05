import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/settings.dart';
import '../services/updater.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'auth_screens.dart';
import 'common.dart';
import 'image_utils.dart';
import 'update_prompt.dart';


const _sections = <(IconData, String)>[
  (Icons.person_rounded, 'Minha conta'),
  (Icons.graphic_eq_rounded, 'Voz e vídeo'),
  (Icons.tune_rounded, 'Aplicativo'),
];

Widget _sectionBody(int i) => switch (i) {
      0 => const ProfileSettings(),
      1 => const VoiceVideoSettings(),
      _ => const AppPrefsSettings(),
    };

/// Abre as configurações (tela cheia).
Future<void> openSettings(BuildContext context, {int section = 0}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsPage(initial: section)));

class SettingsPage extends StatefulWidget {
  final int initial;
  const SettingsPage({super.key, this.initial = 0});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late int section = widget.initial;

  @override
  Widget build(BuildContext context) {
    if (!isWide(context)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Configurações')),
        body: ListView(children: [
          for (var i = 0; i < _sections.length; i++)
            ListTile(
              leading: Icon(_sections[i].$1, color: P.textMuted),
              title: Text(_sections[i].$2),
              trailing: const Icon(Icons.chevron_right_rounded, color: P.textFaint),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Scaffold(appBar: AppBar(title: Text(_sections[i].$2)), body: _sectionBody(i)),
              )),
            ),
        ]),
      );
    }
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Row(children: [
            Container(
              width: 240,
              color: P.bg1,
              child: SafeArea(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
                    child: Text('CONFIGURAÇÕES', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textFaint, letterSpacing: 0.6)),
                  ),
                  for (var i = 0; i < _sections.length; i++)
                    NavTile(
                      leading: Icon(_sections[i].$1, size: 20, color: section == i ? P.text : P.textMuted),
                      title: _sections[i].$2,
                      selected: section == i,
                      onTap: () => setState(() => section = i),
                    ),
                ]),
              ),
            ),
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _sectionBody(section)))),
                Positioned(
                  top: 16,
                  right: 16,
                  child: Column(children: [
                    IconButton.outlined(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.close_rounded)),
                    const Text('ESC', style: TextStyle(fontSize: 11, color: P.textFaint, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Blocos reutilizáveis
// ---------------------------------------------------------------------------
class _Card extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  const _Card({required this.title, this.subtitle, required this.children});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: P.bg1, borderRadius: BorderRadius.circular(14), border: Border.all(color: P.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: const TextStyle(color: P.textMuted, fontSize: 13))),
          const SizedBox(height: 12),
          ...children,
        ]),
      );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: P.textMuted, letterSpacing: 0.5)),
      );
}

class _Switch extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const _Switch({required this.title, this.subtitle, required this.value, this.onChanged});
  @override
  Widget build(BuildContext context) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: P.textFaint, fontSize: 12.5)),
        value: value,
        onChanged: onChanged,
      );
}

class _Select<T> extends StatelessWidget {
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T>? onChanged;
  final String? empty;
  const _Select({required this.value, required this.items, this.onChanged, this.empty});
  @override
  Widget build(BuildContext context) {
    final has = items.any((i) => i.$1 == value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(10)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: has ? value : null,
          hint: Text(empty ?? 'Padrão do sistema', style: const TextStyle(color: P.textMuted)),
          dropdownColor: P.bg3,
          borderRadius: BorderRadius.circular(10),
          items: [for (final i in items) DropdownMenuItem<T>(value: i.$1, child: Text(i.$2, overflow: TextOverflow.ellipsis))],
          onChanged: onChanged == null ? null : (v) => v == null ? null : onChanged!(v),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Minha conta
// ---------------------------------------------------------------------------
class ProfileSettings extends StatefulWidget {
  const ProfileSettings({super.key});
  @override
  State<ProfileSettings> createState() => _ProfileSettingsState();
}

class _ProfileSettingsState extends State<ProfileSettings> {
  late final AppState app = context.read<AppState>();
  late final name = TextEditingController(text: app.me?.displayName);
  late final about = TextEditingController(text: app.me?.about);
  late int accent = app.me?.accent ?? 0;
  bool saving = false;
  bool uploading = false;

  bool get dirty => name.text.trim() != app.me?.displayName || about.text.trim() != app.me?.about || accent != app.me?.accent;

  Future<void> _save() async {
    setState(() => saving = true);
    await runWithToast(context, () => app.updateProfile({'displayName': name.text.trim(), 'about': about.text.trim(), 'accent': accent}), success: 'Perfil salvo!');
    if (mounted) setState(() => saving = false);
  }

  Future<void> _pickAvatar() async {
    final f = await FilePicker.pickFile(type: FileType.image, dialogTitle: 'Escolha sua foto');
    if (f == null || !mounted) return;
    setState(() => uploading = true);
    await runWithToast(context, () async {
      final bytes = await squareThumbnail(await f.readAsBytes());
      final att = await app.uploadFile(bytes, 'avatar.png');
      await app.updateProfile({'avatarUrl': att.url});
    }, success: 'Foto atualizada!');
    if (mounted) setState(() => uploading = false);
  }

  Future<void> _changePassword() async {
    final cur = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Trocar senha'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: cur, obscureText: true, decoration: const InputDecoration(labelText: 'Senha atual')),
          const SizedBox(height: 12),
          TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'Nova senha (mínimo 6)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Trocar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await runWithToast(context, () => app.updateProfile({'currentPassword': cur.text, 'newPassword': next.text}), success: 'Senha alterada!');
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AppState>().me;
    if (me == null) return const SizedBox.shrink();
    final color = P.accent(accent);
    return ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 40), children: [
      if (isWide(context)) const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Minha conta', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
      // Cartão de perfil
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(color: P.bg1, borderRadius: BorderRadius.circular(14), border: Border.all(color: P.border)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 84, decoration: BoxDecoration(gradient: LinearGradient(colors: [color, Color.lerp(color, P.bg0, 0.6)!]))),
          Transform.translate(
            offset: const Offset(0, -36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Stack(children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(color: P.bg1, shape: BoxShape.circle),
                    child: Avatar(user: me, size: 84),
                  ),
                  if (uploading) const Positioned.fill(child: Center(child: CircularProgressIndicator())),
                ]),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(me.displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      Text('@${me.username}', style: const TextStyle(color: P.textMuted)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -24),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(onPressed: uploading ? null : _pickAvatar, icon: const Icon(Icons.photo_camera_rounded, size: 18), label: const Text('Trocar foto')),
                if (me.avatarUrl != null)
                  TextButton(
                    onPressed: () => runWithToast(context, () => app.updateProfile({'avatarUrl': null})),
                    child: const Text('Remover foto', style: TextStyle(color: P.textMuted)),
                  ),
              ]),
            ),
          ),
        ]),
      ),
      _Card(title: 'Perfil', children: [
        const _Label('Nome de exibição'),
        TextField(controller: name, maxLength: 32, decoration: const InputDecoration(counterText: ''), onChanged: (_) => setState(() {})),
        const _Label('Sobre mim'),
        TextField(controller: about, maxLength: 190, maxLines: 3, minLines: 2, decoration: const InputDecoration(hintText: 'Conte algo sobre você'), onChanged: (_) => setState(() {})),
        const _Label('Cor do perfil'),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (var i = 0; i < P.accents.length; i++)
            GestureDetector(
              onTap: () => setState(() => accent = i),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: P.accents[i],
                  shape: BoxShape.circle,
                  border: Border.all(color: accent == i ? Colors.white : Colors.transparent, width: 3),
                ),
                child: accent == i ? const Icon(Icons.check_rounded, size: 18, color: Colors.white) : null,
              ),
            ),
        ]),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(onPressed: dirty && !saving ? _save : null, child: Text(saving ? 'Salvando...' : 'Salvar alterações')),
        ),
      ]),
      _Card(title: 'Status', subtitle: 'Como seus amigos te veem.', children: [
        for (final s in const ['online', 'idle', 'dnd', 'invisible'])
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: s,
            // ignore: deprecated_member_use
            groupValue: me.statusPref,
            // ignore: deprecated_member_use
            onChanged: (v) => runWithToast(context, () => app.updateProfile({'statusPref': v})),
            title: Row(children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: P.presence(s), shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Text(P.presenceLabel(s)),
            ]),
            subtitle: Text(
              switch (s) {
                'idle' => 'Aparece como ausente.',
                'dnd' => 'Sem sons de notificação.',
                'invisible' => 'Você aparece offline, mas pode usar tudo normalmente.',
                _ => 'Disponível para conversar.',
              },
              style: const TextStyle(color: P.textFaint, fontSize: 12.5),
            ),
          ),
      ]),
      _Card(title: 'Segurança', children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('E-mail', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                me.email ?? 'Nenhum. Cadastre para poder recuperar a senha.',
                style: TextStyle(color: me.email == null ? P.yellow : P.textMuted, fontSize: 12.5),
              ),
            ]),
          ),
          OutlinedButton(onPressed: () => editEmailDialog(context), child: Text(me.email == null ? 'Cadastrar' : 'Trocar')),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          const Expanded(child: Text('Senha', style: TextStyle(fontWeight: FontWeight.w600))),
          OutlinedButton(onPressed: _changePassword, child: const Text('Trocar senha')),
        ]),
      ]),
      const _LogoutCard(),
    ]);
  }
}

class _LogoutCard extends StatelessWidget {
  const _LogoutCard();
  @override
  Widget build(BuildContext context) => _Card(title: 'Sessão', children: [
        Row(children: [
          const Expanded(child: Text('Sair desta conta neste aparelho.', style: TextStyle(color: P.textMuted))),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: P.red),
            onPressed: () async {
              if (!await confirm(context, title: 'Sair da conta?', message: 'Você vai precisar entrar de novo.', ok: 'Sair', danger: true)) return;
              if (!context.mounted) return;
              final call = context.read<CallController>();
              final app = context.read<AppState>();
              Navigator.of(context).popUntil((r) => r.isFirst);
              await call.leave(silent: true);
              app.logout();
            },
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sair'),
          ),
        ]),
      ]);
}

// ---------------------------------------------------------------------------
// Voz e vídeo
// ---------------------------------------------------------------------------
class VoiceVideoSettings extends StatefulWidget {
  final bool inDialog;
  const VoiceVideoSettings({super.key, this.inDialog = false});
  @override
  State<VoiceVideoSettings> createState() => _VoiceVideoSettingsState();
}

class _VoiceVideoSettingsState extends State<VoiceVideoSettings> {
  List<MediaDevice> inputs = [], outputs = [], cams = [];
  StreamSubscription? sub;
  LocalVideoTrack? preview;
  bool previewBusy = false;

  bool get desktop => kIsWeb || lkPlatformIsDesktop();

  @override
  void initState() {
    super.initState();
    _load();
    sub = Hardware.instance.onDeviceChange.stream.listen((_) => _load());
  }

  @override
  void dispose() {
    sub?.cancel();
    preview?.stop();
    preview?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await Hardware.instance.enumerateDevices();
      if (!mounted) return;
      setState(() {
        inputs = all.where((d) => d.kind == 'audioinput' && d.deviceId.isNotEmpty).toList();
        outputs = all.where((d) => d.kind == 'audiooutput' && d.deviceId.isNotEmpty).toList();
        cams = all.where((d) => d.kind == 'videoinput' && d.deviceId.isNotEmpty).toList();
      });
    } catch (_) {}
  }

  String _name(MediaDevice d, String fallback, int i) => d.label.isEmpty ? '$fallback ${i + 1}' : d.label;

  Future<void> _togglePreview(CallController call) async {
    if (preview != null) {
      await preview!.stop();
      await preview!.dispose();
      setState(() => preview = null);
      return;
    }
    setState(() => previewBusy = true);
    try {
      final t = await LocalVideoTrack.createCameraTrack(call.cameraCaptureOptions());
      if (!mounted) {
        await t.stop();
        return;
      }
      setState(() => preview = t);
      _load(); // depois da permissão os nomes dos aparelhos aparecem
    } catch (e) {
      if (mounted) toast(context, 'Não foi possível abrir a câmera: $e', error: true);
    } finally {
      if (mounted) setState(() => previewBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSettings>();
    final call = context.watch<CallController>();
    final music = s.micMode == 'music';
    final inCall = call.inCall;

    void micChanged() {
      if (inCall) call.reapplyMicSettings();
    }

    final body = ListView(padding: EdgeInsets.fromLTRB(20, widget.inDialog ? 8 : 24, 20, 40), children: [
      if (isWide(context) && !widget.inDialog)
        const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Voz e vídeo', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
      _Card(title: 'Microfone', children: [
        if (inputs.isNotEmpty && desktop) ...[
          const _Label('Dispositivo de entrada'),
          _Select<String>(
            value: s.audioInputId,
            items: [for (var i = 0; i < inputs.length; i++) (inputs[i].deviceId, _name(inputs[i], 'Microfone', i))],
            onChanged: (id) => call.setInputDevice(inputs.firstWhere((d) => d.deviceId == id)),
          ),
        ],
        const _Label('Modo do microfone'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'voice', icon: Icon(Icons.record_voice_over_rounded), label: Text('Voz')),
            ButtonSegment(value: 'music', icon: Icon(Icons.music_note_rounded), label: Text('Música / alta fidelidade')),
          ],
          selected: {s.micMode},
          onSelectionChanged: (v) {
            s.micMode = v.first;
            micChanged();
          },
        ),
        const SizedBox(height: 8),
        Text(
          music
              ? 'Áudio estéreo em alta qualidade (128 kbps), sem filtros. Ótimo para tocar instrumentos ou mostrar músicas. Use fone de ouvido.'
              : 'Voz cristalina (Opus 64 kbps) com redundância contra perda de pacotes. Ideal para conversar.',
          style: const TextStyle(color: P.textFaint, fontSize: 12.5),
        ),
        const SizedBox(height: 4),
        _Switch(
          title: 'Supressão de ruído',
          subtitle: 'Remove barulho de fundo (ventilador, teclado, rua).',
          value: s.noiseSuppression && !music,
          onChanged: music
              ? null
              : (v) {
                  s.noiseSuppression = v;
                  micChanged();
                },
        ),
        _Switch(
          title: 'Cancelamento de eco',
          subtitle: 'Evita que os outros escutem a própria voz voltando.',
          value: s.echoCancellation && !music,
          onChanged: music
              ? null
              : (v) {
                  s.echoCancellation = v;
                  micChanged();
                },
        ),
        _Switch(
          title: 'Ganho automático',
          subtitle: 'Ajusta o volume do microfone sozinho.',
          value: s.autoGain && !music,
          onChanged: music
              ? null
              : (v) {
                  s.autoGain = v;
                  micChanged();
                },
        ),
      ]),
      if (outputs.isNotEmpty && desktop)
        _Card(title: 'Saída de áudio', children: [
          _Select<String>(
            value: s.audioOutputId,
            items: [for (var i = 0; i < outputs.length; i++) (outputs[i].deviceId, _name(outputs[i], 'Alto-falante', i))],
            onChanged: (id) => call.setOutputDevice(outputs.firstWhere((d) => d.deviceId == id)),
          ),
        ]),
      _Card(title: 'Câmera', children: [
        if (cams.length > 1 && desktop) ...[
          const _Label('Dispositivo'),
          _Select<String>(
            value: s.videoInputId,
            items: [for (var i = 0; i < cams.length; i++) (cams[i].deviceId, _name(cams[i], 'Câmera', i))],
            onChanged: (id) => call.setVideoDevice(cams.firstWhere((d) => d.deviceId == id)),
          ),
        ],
        const _Label('Qualidade da câmera'),
        _Select<int>(
          value: s.cameraQuality,
          items: const [(360, '360p (economiza internet)'), (540, '540p'), (720, '720p HD (recomendado)'), (1080, '1080p Full HD')],
          onChanged: (v) => s.cameraQuality = v,
        ),
        const SizedBox(height: 6),
        const Text('Vale na próxima vez que ligar a câmera. Quem tem internet fraca recebe uma versão menor automaticamente.', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
        const SizedBox(height: 12),
        if (preview != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(aspectRatio: 16 / 9, child: Container(color: Colors.black, child: VideoTrackRenderer(preview!, mirrorMode: VideoViewMirrorMode.mirror))),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: previewBusy || (call.camera && preview == null) ? null : () => _togglePreview(call),
            icon: Icon(preview == null ? Icons.videocam_rounded : Icons.videocam_off_rounded, size: 18),
            label: Text(preview == null ? (call.camera ? 'Câmera em uso na chamada' : 'Testar câmera') : 'Parar teste'),
          ),
        ),
      ]),
      _Card(title: 'Compartilhamento de tela', children: [
        const _Label('Resolução e fluidez'),
        _Select<String>(
          value: s.screenQuality,
          items: [for (final p in screenPresets) (p.id, p.label)],
          onChanged: (v) => s.screenQuality = v,
        ),
        const SizedBox(height: 6),
        const Text(
          '60 fps é ótimo para jogos e vídeos; 1440p/4K pedem uma internet boa (8–15 Mbps de upload).',
          style: TextStyle(color: P.textFaint, fontSize: 12.5),
        ),
        if (kIsWeb || lkPlatformIs(PlatformType.windows) || lkPlatformIs(PlatformType.android))
          _Switch(
            title: 'Transmitir o som junto com a tela',
            subtitle: kIsWeb
                ? 'O navegador pergunta se quer incluir o som da aba ou do sistema.'
                : lkPlatformIs(PlatformType.android)
                    ? 'Vai o som do vídeo, música ou jogo, sem as vozes da chamada (não dá eco). Precisa do Android 10 ou mais novo.'
                    : 'Vai o som do vídeo, música ou jogo, sem as vozes da chamada (não dá eco). '
                        'Se escolher uma janela, vai só o som daquele programa.',
            value: s.screenAudio,
            onChanged: (v) => s.screenAudio = v,
          )
        else
          const Padding(
            padding: EdgeInsets.only(top: 12, bottom: 4),
            child: Text(
              'Neste aparelho a tela é transmitida sem o som. Para mostrar um vídeo ou música com som, '
              'use o modo "Música / alta fidelidade" do microfone.',
              style: TextStyle(color: P.textFaint, fontSize: 12.5),
            ),
          ),
        const _Label('Codec de vídeo'),
        _Select<String>(
          value: s.videoCodec,
          items: const [
            ('vp8', 'VP8 — compatível com tudo (recomendado)'),
            ('h264', 'H.264 — usa aceleração de hardware, mais leve'),
            ('vp9', 'VP9 — melhor qualidade com menos internet'),
            ('av1', 'AV1 — o mais eficiente (aparelhos novos)'),
          ],
          onChanged: (v) => s.videoCodec = v,
        ),
      ]),
    ]);

    if (!widget.inDialog) return body;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
        child: Row(children: [
          const Expanded(child: Text('Voz e vídeo', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          IconButton(tooltip: 'Fechar', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ]),
      ),
      Expanded(child: body),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Aplicativo
// ---------------------------------------------------------------------------
class AppPrefsSettings extends StatelessWidget {
  const AppPrefsSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSettings>();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 40), children: [
      if (isWide(context)) const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Aplicativo', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
      _Card(title: 'Sons', children: [
        _Switch(
          title: 'Sons do app',
          subtitle: 'Mensagens novas, entrar/sair da chamada, microfone. (No modo "Não perturbe" ficam mudos.)',
          value: s.sounds,
          onChanged: (v) => s.sounds = v,
        ),
      ]),
      _Card(title: 'Sobre o Papo', children: [
        Row(children: [
          const Expanded(child: Text('Versão $appVersion', style: TextStyle(color: P.textMuted))),
          if (Updater.supported) OutlinedButton(onPressed: () => checkForUpdate(context, manual: true), child: const Text('Procurar atualização')),
        ]),
        const SizedBox(height: 4),
        const Text('Chamadas de voz e vídeo, compartilhamento de tela e chat — feito para você e seus amigos.', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
      ]),
    ]);
  }
}

/// Janela para cadastrar ou trocar o e-mail da conta. Devolve true se salvou.
Future<bool> editEmailDialog(BuildContext context, {bool firstTime = false}) async {
  final app = context.read<AppState>();
  final ctrl = TextEditingController(text: app.me?.email ?? '');
  String? error;
  var busy = false;
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: !firstTime,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Future<void> save() async {
          if (!looksLikeEmail(ctrl.text)) {
            setState(() => error = 'Digite um e-mail válido.');
            return;
          }
          setState(() {
            busy = true;
            error = null;
          });
          try {
            await app.updateProfile({'email': ctrl.text.trim()});
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            setState(() {
              busy = false;
              error = errorText(e);
            });
          }
        }

        return AlertDialog(
          title: Text(firstTime ? 'Cadastre seu e-mail' : 'Seu e-mail'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'Se um dia você esquecer a senha, o Papo manda um código para esse e-mail. Ninguém mais vê ele.',
              style: TextStyle(color: P.textMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(hintText: 'ex.: joao@gmail.com', prefixIcon: Icon(Icons.mail_outline_rounded, color: P.textFaint)),
              onSubmitted: (_) => save(),
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: const TextStyle(color: P.red, fontSize: 13)),
            ],
          ]),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx, false),
              child: Text(firstTime ? 'Agora não' : 'Cancelar', style: const TextStyle(color: P.textMuted)),
            ),
            FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Salvando...' : 'Salvar')),
          ],
        );
      },
    ),
  );
  if (saved == true && context.mounted) toast(context, 'E-mail salvo!');
  return saved == true;
}

/// Pergunta uma vez (por conta) se a pessoa quer cadastrar o e-mail.
Future<void> maybeAskForEmail(BuildContext context) async {
  final app = context.read<AppState>();
  final me = app.me;
  if (me == null || me.email != null || app.settings.askedEmail(me.id)) return;
  app.settings.setAskedEmail(me.id);
  await editEmailDialog(context, firstTime: true);
}
