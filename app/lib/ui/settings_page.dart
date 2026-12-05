import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../models.dart';
import '../services/api.dart';
import '../services/settings.dart';
import '../services/updater.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'account_switcher.dart';
import 'color_picker.dart';
import 'image_crop.dart';
import 'profile_card.dart';
import 'username_input.dart';
import 'security_settings.dart';
import 'settings_widgets.dart';
import 'update_prompt.dart';


const _sections = <(IconData, String)>[
  (Icons.person_rounded, 'Minha conta'),
  (Icons.shield_rounded, 'Segurança'),
  (Icons.graphic_eq_rounded, 'Voz e vídeo'),
  (Icons.tune_rounded, 'Aplicativo'),
];

/// Seções das configurações (para abrir direto numa delas).
abstract final class SettingsSection {
  static const account = 0;
  static const security = 1;
  static const voice = 2;
  static const app = 3;
}

Widget _sectionBody(int i) => switch (i) {
      SettingsSection.account => const ProfileSettings(),
      SettingsSection.security => const SecuritySettings(),
      SettingsSection.voice => const VoiceVideoSettings(),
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

  void select(int i) => setState(() => section = i);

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
  // Mudanças ainda não salvas (aparecem na prévia na hora).
  late int accent = app.me?.accent ?? 0;
  late int? accent2 = app.me?.accent2;
  late String? avatarUrl = app.me?.avatarUrl;
  late String? bannerUrl = app.me?.bannerUrl;
  bool saving = false;
  bool uploadingAvatar = false;
  bool uploadingBanner = false;

  Map<String, dynamic> get _changes {
    final me = app.me;
    if (me == null) return const {};
    return {
      if (name.text.trim() != me.displayName) 'displayName': name.text.trim(),
      if (about.text.trim() != me.about) 'about': about.text.trim(),
      if (accent != me.accent) 'accent': accent,
      if (accent2 != me.accent2) 'accent2': accent2,
      if (avatarUrl != me.avatarUrl) 'avatarUrl': avatarUrl,
      if (bannerUrl != me.bannerUrl) 'bannerUrl': bannerUrl,
    };
  }

  bool get dirty => _changes.isNotEmpty;

  void _undo() {
    final me = app.me;
    if (me == null) return;
    setState(() {
      name.text = me.displayName;
      about.text = me.about;
      accent = me.accent;
      accent2 = me.accent2;
      avatarUrl = me.avatarUrl;
      bannerUrl = me.bannerUrl;
    });
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) {
      toast(context, 'Coloque um nome de exibição.', error: true);
      return;
    }
    setState(() => saving = true);
    await runWithToast(context, () => app.updateProfile(_changes), success: 'Perfil salvo!');
    if (mounted) setState(() => saving = false);
  }

  /// Escolhe a imagem, abre a tela de enquadrar e envia (só vale depois de salvar).
  Future<void> _pick(CropShape shape) async {
    final avatar = shape == CropShape.avatar;
    final f = await FilePicker.pickFile(type: FileType.image, dialogTitle: avatar ? 'Escolha sua foto' : 'Escolha a capa');
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    CroppedImage? crop;
    try {
      crop = await cropImage(context, bytes, shape: shape);
    } catch (e) {
      debugPrint('Papo: não abriu a imagem: $e');
      if (mounted) toast(context, e is FormatException ? e.message : 'Não deu para abrir essa imagem. Tente outra.', error: true);
      return;
    }
    if (crop == null || !mounted) return;
    final c = crop;
    setState(() => avatar ? uploadingAvatar = true : uploadingBanner = true);
    final att = await runWithToast(context, () => app.uploadFile(c.bytes, c.filename));
    if (!mounted) return;
    setState(() {
      if (avatar) {
        uploadingAvatar = false;
        if (att != null) avatarUrl = att.url;
      } else {
        uploadingBanner = false;
        if (att != null) bannerUrl = att.url;
      }
    });
  }

  Future<void> _confirmLeave(bool didPop) async {
    if (didPop) return;
    final leave = await confirm(
      context,
      title: 'Sair sem salvar?',
      message: 'Você mudou o seu perfil e ainda não salvou.',
      ok: 'Sair sem salvar',
      cancel: 'Continuar editando',
      danger: true,
    );
    if (leave && mounted) {
      _undo();
      // espera redesenhar (sem alterações, a tela deixa sair) e sai
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }

  @override
  void dispose() {
    name.dispose();
    about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final me = app.me;
    if (me == null) return const SizedBox.shrink();
    final preview = User(
      id: me.id,
      username: me.username,
      displayName: name.text.trim().isEmpty ? me.username : name.text.trim(),
      avatarUrl: avatarUrl,
      accent: accent,
      about: about.text.trim(),
      bannerUrl: bannerUrl,
      accent2: accent2,
      createdAt: me.createdAt,
    );
    final busy = uploadingAvatar || uploadingBanner;
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) => _confirmLeave(didPop),
      child: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 110), children: [
          if (isWide(context)) const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Minha conta', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
          const SettingsLabel('Prévia do seu perfil'),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: ProfileCard(
                user: preview,
                presence: app.presenceOf(me.id),
                onEditAvatar: busy ? null : () => _pick(CropShape.avatar),
                onEditBanner: busy ? null : () => _pick(CropShape.banner),
                busyAvatar: uploadingAvatar,
                busyBanner: uploadingBanner,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: busy ? null : () => _pick(CropShape.avatar),
              icon: const Icon(Icons.photo_camera_rounded, size: 18),
              label: Text(avatarUrl == null ? 'Pôr foto' : 'Trocar foto'),
            ),
            FilledButton.tonalIcon(
              onPressed: busy ? null : () => _pick(CropShape.banner),
              icon: const Icon(Icons.panorama_rounded, size: 18),
              label: Text(bannerUrl == null ? 'Pôr capa' : 'Trocar capa'),
            ),
            if (avatarUrl != null)
              TextButton(onPressed: busy ? null : () => setState(() => avatarUrl = null), child: const Text('Tirar foto', style: TextStyle(color: P.textMuted))),
            if (bannerUrl != null)
              TextButton(onPressed: busy ? null : () => setState(() => bannerUrl = null), child: const Text('Tirar capa', style: TextStyle(color: P.textMuted))),
          ]),
          const SizedBox(height: 20),
          SettingsCard(title: 'Perfil', icon: Icons.badge_outlined, children: [
            const SettingsLabel('Nome de exibição'),
            TextField(
              controller: name,
              maxLength: 32,
              decoration: const InputDecoration(counterText: '', hintText: 'Como você quer ser chamado'),
              onChanged: (_) => setState(() {}),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Pode ser qualquer nome, com acento, espaço e emoji. Não precisa ser único.', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
            ),
            const SettingsLabel('Sobre mim'),
            TextField(
              controller: about,
              maxLength: 190,
              maxLines: 4,
              minLines: 2,
              decoration: const InputDecoration(hintText: 'Conte algo sobre você'),
              onChanged: (_) => setState(() {}),
            ),
          ]),
          SettingsCard(title: 'Cores', icon: Icons.palette_outlined, children: [
            const SettingsLabel('Cor do perfil'),
            ColorSwatches(value: accent, customTitle: 'Cor do perfil', onChanged: (v) => setState(() => accent = v)),
            const SizedBox(height: 6),
            const SettingsLabel('Segunda cor da capa'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(
                label: const Text('Automática'),
                selected: accent2 == null,
                onSelected: (_) => setState(() => accent2 = null),
              ),
            ]),
            const SizedBox(height: 10),
            ColorSwatches(value: accent2, customTitle: 'Segunda cor da capa', onChanged: (v) => setState(() => accent2 = v)),
            if (bannerUrl != null)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Sua capa tem uma imagem: as cores aparecem na borda e no fundo do cartão.', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
              ),
          ]),
          SettingsCard(
            title: 'Nome de usuário',
            icon: Icons.alternate_email_rounded,
            subtitle: 'É com ele que seus amigos te adicionam. Você também entra no Papo com ele (ou com o e-mail).',
            children: [
              Row(children: [
                Expanded(child: Text('@${me.username}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                OutlinedButton(onPressed: () => changeUsernameDialog(context), child: const Text('Trocar')),
              ]),
            ],
          ),
          SettingsCard(title: 'Status', subtitle: 'Como seus amigos te veem.', children: [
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
          _SecurityShortcut(me: me),
          const _LogoutCard(),
        ]),
        // Barra "alterações não salvas" (aparece só quando mudou algo)
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: IgnorePointer(
            ignoring: !dirty,
            child: AnimatedSlide(
              offset: dirty ? Offset.zero : const Offset(0, 1.6),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: dirty ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Material(
                      color: P.bg0,
                      elevation: 10,
                      shadowColor: Colors.black,
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                        child: Row(children: [
                          Expanded(
                            child: Text(
                              isWide(context) ? 'Você tem alterações não salvas.' : 'Alterações não salvas',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton(onPressed: saving ? null : _undo, child: const Text('Desfazer', style: TextStyle(color: P.textMuted))),
                          const SizedBox(width: 4),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: P.green),
                            onPressed: saving || busy ? null : _save,
                            child: Text(saving ? 'Salvando...' : 'Salvar'),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Trocar o @ (pede a senha, porque ele também serve para entrar).
Future<void> changeUsernameDialog(BuildContext context) async {
  final app = context.read<AppState>();
  final me = app.me;
  if (me == null) return;
  final user = TextEditingController(text: me.username);
  final pass = TextEditingController();
  String? error;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      Future<void> submit() async {
        final u = user.text.trim();
        if (u == me.username) return Navigator.pop(ctx);
        if (!isValidUsername(u)) {
          set(() => error = 'Use de 3 a 32 letras minúsculas, números, "_" ou ".".');
          return;
        }
        if (pass.text.isEmpty) {
          set(() => error = 'Digite a sua senha para confirmar.');
          return;
        }
        set(() {
          busy = true;
          error = null;
        });
        try {
          await app.updateProfile({'username': u, 'currentPassword': pass.text});
          if (ctx.mounted) Navigator.pop(ctx);
          if (context.mounted) toast(context, 'Pronto! Agora você é @$u.');
        } on ApiException catch (e) {
          set(() {
            busy = false;
            error = e.code == 'bad_password' ? 'Senha incorreta.' : e.message;
          });
        }
      }

      return AlertDialog(
        scrollable: true,
        title: const Text('Trocar nome de usuário'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SettingsLabel('Novo nome de usuário'),
            TextField(
              controller: user,
              autofocus: true,
              autocorrect: false,
              inputFormatters: [UsernameFormatter()],
              decoration: const InputDecoration(prefixText: '@', hintText: 'joao.silva'),
              onSubmitted: (_) => submit(),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Letras minúsculas, números, "_" e "." — espaço vira ponto.', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
            ),
            const SettingsLabel('Sua senha'),
            TextField(controller: pass, obscureText: true, onSubmitted: (_) => submit()),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: const TextStyle(color: P.red))),
          ]),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
          FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'Trocando...' : 'Trocar')),
        ],
      );
    }),
  );
  user.dispose();
  pass.dispose();
}

/// Atalho em "Minha conta" para a seção Segurança (mostra o que falta proteger).
class _SecurityShortcut extends StatelessWidget {
  final SelfUser me;
  const _SecurityShortcut({required this.me});
  @override
  Widget build(BuildContext context) {
    final ok = me.emailVerified && me.twoFactor != null;
    final text = me.email == null
        ? 'Cadastre um e-mail para proteger a sua conta.'
        : (!me.emailVerified
            ? 'Confirme o seu e-mail.'
            : (me.twoFactor == null ? 'Ligue a verificação em 2 etapas.' : 'E-mail confirmado e verificação em 2 etapas ligada.'));
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: P.bg1,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (isWide(context)) {
              context.findAncestorStateOfType<_SettingsPageState>()?.select(SettingsSection.security);
            } else {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Scaffold(appBar: AppBar(title: const Text('Segurança')), body: const SecuritySettings()),
              ));
            }
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: P.border)),
            child: Row(children: [
              Icon(ok ? Icons.verified_user_rounded : Icons.shield_outlined, color: ok ? P.green : P.yellow),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Segurança, senha e aparelhos', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(text, style: TextStyle(color: ok ? P.textMuted : P.yellow, fontSize: 12.5)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: P.textFaint),
            ]),
          ),
        ),
      ),
    );
  }
}

class _LogoutCard extends StatelessWidget {
  const _LogoutCard();
  @override
  Widget build(BuildContext context) {
    final others = context.watch<AppState>().otherAccounts.length;
    return SettingsCard(
      title: 'Contas neste aparelho',
      subtitle: others == 0
          ? 'Use mais de uma conta no Papo e troque com um toque, sem digitar a senha.'
          : 'Você tem mais ${others == 1 ? '1 conta salva' : '$others contas salvas'} aqui.',
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            onPressed: () => showAccountSwitcher(context),
            icon: const Icon(Icons.switch_account_rounded, size: 18),
            label: Text(others == 0 ? 'Adicionar conta' : 'Trocar de conta'),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: P.red, side: BorderSide(color: P.red.withValues(alpha: 0.5))),
            onPressed: () async {
              final ok = await confirm(
                context,
                title: 'Sair da conta?',
                message: others == 0
                    ? 'Você vai precisar da senha para entrar de novo.'
                    : 'Esta conta sai deste aparelho (as outras continuam). Para voltar, vai precisar da senha.',
                ok: 'Sair',
                danger: true,
              );
              if (!ok || !context.mounted) return;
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
      ],
    );
  }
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
      SettingsCard(title: 'Microfone', children: [
        if (inputs.isNotEmpty && desktop) ...[
          const SettingsLabel('Dispositivo de entrada'),
          _Select<String>(
            value: s.audioInputId,
            items: [for (var i = 0; i < inputs.length; i++) (inputs[i].deviceId, _name(inputs[i], 'Microfone', i))],
            onChanged: (id) => call.setInputDevice(inputs.firstWhere((d) => d.deviceId == id)),
          ),
        ],
        const SettingsLabel('Modo do microfone'),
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
        SettingsSwitch(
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
        SettingsSwitch(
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
        SettingsSwitch(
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
        SettingsCard(title: 'Saída de áudio', children: [
          _Select<String>(
            value: s.audioOutputId,
            items: [for (var i = 0; i < outputs.length; i++) (outputs[i].deviceId, _name(outputs[i], 'Alto-falante', i))],
            onChanged: (id) => call.setOutputDevice(outputs.firstWhere((d) => d.deviceId == id)),
          ),
        ]),
      SettingsCard(title: 'Câmera', children: [
        if (cams.length > 1 && desktop) ...[
          const SettingsLabel('Dispositivo'),
          _Select<String>(
            value: s.videoInputId,
            items: [for (var i = 0; i < cams.length; i++) (cams[i].deviceId, _name(cams[i], 'Câmera', i))],
            onChanged: (id) => call.setVideoDevice(cams.firstWhere((d) => d.deviceId == id)),
          ),
        ],
        const SettingsLabel('Qualidade da câmera'),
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
      SettingsCard(title: 'Compartilhamento de tela', children: [
        const SettingsLabel('Resolução e fluidez'),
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
          SettingsSwitch(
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
        const SettingsLabel('Codec de vídeo'),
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
      SettingsCard(title: 'Sons', children: [
        SettingsSwitch(
          title: 'Sons do app',
          subtitle: 'Mensagens novas, entrar/sair da chamada, microfone. (No modo "Não perturbe" ficam mudos.)',
          value: s.sounds,
          onChanged: (v) => s.sounds = v,
        ),
      ]),
      SettingsCard(title: 'Sobre o Papo', children: [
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
