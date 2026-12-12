import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/spotify_auth_notifier.dart';
import '../../core/auth/spotify_session.dart';
import '../../core/auth/yt_session.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/source_badge.dart';
import '../../core/ui/kit/toast.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import '../../core/ui/widgets/neu_text_field.dart';
import 'spotify_webview_login_screen.dart';
import 'webview_login_screen.dart';

Future<bool> connectYouTube(BuildContext context, WidgetRef ref) async {
  final capture = await Navigator.of(context).push<LoginCapture>(
    MaterialPageRoute(builder: (_) => const WebViewLoginScreen()),
  );
  if (capture == null || !context.mounted) return false;
  final ok = await ref.read(authProvider.notifier).signIn(capture);
  if (context.mounted) {
    showToast(
      context,
      ok
          ? 'YouTube Music connected'
          : (ref.read(authProvider).error ?? 'Sign-in failed — please try again'),
      icon: ok ? Icons.check_circle_rounded : Icons.error_outline,
      error: !ok,
    );
  }
  return ok;
}

Future<bool> connectSpotify(BuildContext context, WidgetRef ref) async {
  final result = await Navigator.of(context).push<Object?>(
    MaterialPageRoute(builder: (_) => const SpotifyWebViewLoginScreen()),
  );
  if (result == null || !context.mounted) return false;
  if (result == true) {
    showToast(context, 'Spotify connected', icon: Icons.check_circle_rounded);
    return true;
  }
  if (result is! SpotifyLoginCapture) return false;

  final ok = await ref.read(spotifyAuthProvider.notifier).signIn(result);
  if (context.mounted) {
    showToast(
      context,
      ok
          ? 'Spotify connected'
          : (ref.read(spotifyAuthProvider).error ?? 'Spotify sign-in failed'),
      icon: ok ? Icons.check_circle_rounded : Icons.error_outline,
      error: !ok,
    );
  }
  return ok;
}

/// Accepts a bare `sp_dc` value or a full `Cookie:` header.
Future<bool?> showSpotifyManualEntry(BuildContext context, WidgetRef ref) {
  return showNeuSheet<bool>((_) => _SpotifyManualEntrySheet(ref: ref));
}

class _SpotifyManualEntrySheet extends StatefulWidget {
  final WidgetRef ref;
  const _SpotifyManualEntrySheet({required this.ref});

  @override
  State<_SpotifyManualEntrySheet> createState() =>
      _SpotifyManualEntrySheetState();
}

class _SpotifyManualEntrySheetState extends State<_SpotifyManualEntrySheet> {
  final _tokenController = TextEditingController();
  final _spKeyController = TextEditingController();
  bool _showAdvanced = false;
  bool _showTutorial = false;
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _tokenController.dispose();
    _spKeyController.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      showToast(context, 'Clipboard is empty', error: true);
      return;
    }
    setState(() {
      _tokenController.text = text;
      _error = null;
    });
    showToast(context, 'Pasted from clipboard', icon: Icons.content_paste_rounded);
  }

  Future<void> _connect() async {
    final input = _tokenController.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Please enter or paste your sp_dc token.');
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await widget.ref
        .read(spotifyAuthProvider.notifier)
        .signInWithManualToken(input, manualSpKey: _spKeyController.text);
    if (!mounted) return;
    if (res.ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _isLoading = false;
        _error = res.error ?? 'Authentication failed. Check your sp_dc token.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final caption = NeuTheme.caption(context, size: 12.5).copyWith(height: 1.45);

    Widget step(int n, String title, String desc) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Text('$n.',
                    style: NeuTheme.body(context,
                        size: 13, weight: FontWeight.w700, color: accent)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: NeuTheme.body(context,
                            size: 13, weight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(desc, style: caption),
                  ],
                ),
              ),
            ],
          ),
        );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          22, 14, 22, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ServiceLogo(source: FlipSource.spotify, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('MANUAL SPOTIFY LOGIN',
                        style: NeuTheme.display(context, size: 15)),
                    const SizedBox(height: 2),
                    Text('Authenticate via your sp_dc session cookie',
                        style: NeuTheme.caption(context, size: 12)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          NeuContainer(
            borderRadius: NeuTheme.radiusMd,
            isInset: true,
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Paste your Spotify sp_dc cookie or full browser Cookie header. Credentials stay private on your device.',
                    style: caption,
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            NeuContainer(
              borderRadius: NeuTheme.radiusMd,
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: NeuTheme.body(context,
                    size: 13, weight: FontWeight.w600, color: NeuTheme.error),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text('SPOTIFY COOKIE / SP_DC',
                    style: NeuTheme.label(context)),
              ),
              GestureDetector(
                onTap: _paste,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.content_paste_rounded, size: 15, color: accent),
                    const SizedBox(width: 4),
                    Text('Paste',
                        style: NeuTheme.body(context,
                            size: 12.5,
                            weight: FontWeight.w700,
                            color: accent)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          NeuTextField(
            controller: _tokenController,
            hintText: 'Paste sp_dc token (e.g. AQB4...)',
            prefixIcon: Icons.key_rounded,
            maxLines: 3,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _connect(),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Advanced (Optional sp_key)',
                      style: NeuTheme.body(context,
                          size: 12.5, weight: FontWeight.w600, color: accent)),
                  Icon(
                    _showAdvanced
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: accent,
                  ),
                ],
              ),
            ),
          ),
          if (_showAdvanced) ...[
            const SizedBox(height: 8),
            NeuTextField(
              controller: _spKeyController,
              hintText: 'Optional sp_key value',
              prefixIcon: Icons.vpn_key_outlined,
              onSubmitted: (_) => _connect(),
            ),
          ],
          const SizedBox(height: 12),
          NeuContainer(
            borderRadius: NeuTheme.radiusMd,
            padding: const EdgeInsets.all(14),
            onTap: () => setState(() => _showTutorial = !_showTutorial),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.help_outline_rounded, size: 18, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('How to get your sp_dc cookie',
                          style: NeuTheme.body(context,
                              size: 13,
                              weight: FontWeight.w700,
                              color: accent)),
                    ),
                    Icon(
                      _showTutorial
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                      color: accent,
                    ),
                  ],
                ),
                if (_showTutorial) ...[
                  const SizedBox(height: 12),
                  step(1, 'Open Spotify Web',
                      'Go to open.spotify.com in your browser and log in.'),
                  step(2, 'Open Developer Tools',
                      'Press F12 (or right-click and select Inspect).'),
                  step(3, 'Locate Cookies',
                      'Open Application (or Storage) -> Cookies -> https://open.spotify.com.'),
                  step(4, 'Copy sp_dc',
                      'Find the cookie named sp_dc, copy its value, and paste it above.'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  borderRadius: 20,
                  onPressed:
                      _isLoading ? null : () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: NeuButton.accent(
                  borderRadius: 20,
                  onPressed: _isLoading ? null : _connect,
                  child: _isLoading
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: NeuTheme.onAccent(accent),
                          ),
                        )
                      : const Text('Connect'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
