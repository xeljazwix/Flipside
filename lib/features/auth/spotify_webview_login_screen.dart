import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/api/spotify_parser.dart';
import '../../core/api/spotify_service.dart';
import '../../core/auth/spotify_session.dart';
import '../../core/models/music_models.dart';
import '../../core/support/platform.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/source_badge.dart';
import '../../core/ui/kit/toast.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import 'connect_flows.dart';

/// Loads accounts.spotify.com, reads `sp_dc` and `sp_key` through the native
/// `com.flipside/auth` channel (so HttpOnly cookies are included) and injects a
/// small JS interceptor for web-player Bearer tokens as a fast path. Pops with
/// a [SpotifyLoginCapture], `true` after the manual `sp_dc` sheet, or null if
/// dismissed.
class SpotifyWebViewLoginScreen extends ConsumerStatefulWidget {
  const SpotifyWebViewLoginScreen({super.key});

  @override
  ConsumerState<SpotifyWebViewLoginScreen> createState() =>
      _SpotifyWebViewLoginScreenState();
}

class _SpotifyWebViewLoginScreenState
    extends ConsumerState<SpotifyWebViewLoginScreen> {
  static const _channel = MethodChannel('com.flipside/auth');
  static const _mobileUa =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36';

  late final WebViewController _controller;
  bool _isLoading = true;
  bool _hasError = false;
  bool _done = false;
  bool _capturing = false;
  int _progress = 0;
  String? _errorMessage;
  String? _currentUrl;
  Timer? _pollTimer;

  static const _hookJs = r'''
(function() {
  if (window.__sf_hook) return;
  window.__sf_hook = true;

  function sendToken(t) {
    if (t && typeof t === 'string' && t.length > 20 && window.SpotifyNativeBridge) {
      window.SpotifyNativeBridge.postMessage(JSON.stringify({
        accessToken: t,
        expiresAtMs: Date.now() + 3600000
      }));
    }
  }

  try {
    var origFetch = window.fetch;
    if (origFetch) {
      window.fetch = function() {
        try {
          var opts = arguments[1] || (typeof arguments[0] === 'object' ? arguments[0] : {});
          var headers = opts ? opts.headers : null;
          if (headers) {
            var auth = null;
            if (typeof Headers !== 'undefined' && headers instanceof Headers) {
              auth = headers.get('authorization') || headers.get('Authorization');
            } else if (typeof headers === 'object') {
              auth = headers['authorization'] || headers['Authorization'];
            }
            if (auth && typeof auth === 'string' && auth.indexOf('Bearer ') === 0) {
              sendToken(auth.substring(7));
            }
          }
        } catch (e) {}
        return origFetch.apply(this, arguments);
      };
    }

    var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
    XMLHttpRequest.prototype.setRequestHeader = function(header, value) {
      try {
        if (header && header.toLowerCase() === 'authorization' &&
            value && value.indexOf('Bearer ') === 0) {
          sendToken(value.substring(7));
        }
      } catch (e) {}
      return origSetHeader.apply(this, arguments);
    };

    if (window.__spotify && window.__spotify.session && window.__spotify.session.accessToken) {
      sendToken(window.__spotify.session.accessToken);
    }
    for (var i = 0; i < sessionStorage.length; i++) {
      var val = sessionStorage.getItem(sessionStorage.key(i)) || '';
      var m = val.match(/"accessToken":"([^"]+)"/) || val.match(/Bearer\s+([A-Za-z0-9_-]{50,})/);
      if (m && m[1]) sendToken(m[1]);
    }
  } catch (e) {}
})();
''';

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(onIPhone ? kIPhoneSafari : _mobileUa)
      ..addJavaScriptChannel(
        'SpotifyNativeBridge',
        onMessageReceived: (msg) => _onBridgeMessage(msg.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            // iOS also asks about frames inside the page.
            if (!request.isMainFrame) return NavigationDecision.navigate;
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.scheme == 'http' || uri.scheme == 'https') {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (url) {
            _currentUrl = url;
            if (mounted) {
              setState(() {
                _isLoading = true;
                _hasError = false;
              });
            }
            _injectHook();
            _checkCookies(url);
          },
          onPageFinished: (url) {
            _currentUrl = url;
            if (mounted) setState(() => _isLoading = false);
            _injectHook();
            _checkCookies(url);
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null) {
              _currentUrl = url;
              _checkCookies(url);
            }
          },
          onWebResourceError: (error) {
            // iOS reports a load replaced by the next one (a redirect, a
            // refresh) as an error too; the page is fine.
            if (onIPhone && const {-999, 102}.contains(error.errorCode)) return;
            if ((error.isForMainFrame ?? false) && mounted && !_done) {
              setState(() {
                _isLoading = false;
                _hasError = true;
                _errorMessage = error.description;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(SpotifyService.loginUrl));

    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_done || !mounted) return;
      String? url;
      try {
        url = await _controller.currentUrl();
      } catch (_) {}
      await _checkCookies(url ?? _currentUrl);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _injectHook() {
    _controller.runJavaScript(_hookJs).catchError((_) {});
  }

  Future<String> _cookiesFor(String url) async {
    try {
      return await _channel.invokeMethod<String>('getCookies', {'url': url}) ??
          '';
    } catch (e) {
      debugPrint('[SpotifyLogin] cookie read error: $e');
      return '';
    }
  }

  Future<({String spDc, String spKey})> _readSpotifyCookies(
      [String? currentUrl]) async {
    final urls = [
      'https://open.spotify.com',
      'https://accounts.spotify.com',
      'https://spotify.com',
      if (currentUrl != null && currentUrl.isNotEmpty) currentUrl,
    ];
    final jars = await Future.wait(urls.map(_cookiesFor));
    final combined = jars.where((s) => s.isNotEmpty).join('; ');
    return SpotifyParser.parseCookieInput(combined);
  }

  Future<void> _checkCookies([String? url]) async {
    if (_done || _capturing || !mounted) return;
    _capturing = true;
    try {
      final parsed = await _readSpotifyCookies(url);
      if (parsed.spDc.isEmpty || _done || !mounted) return;
      _finishWith(SpotifyLoginCapture(spDc: parsed.spDc, spKey: parsed.spKey));
    } finally {
      _capturing = false;
    }
  }

  Future<void> _onBridgeMessage(String raw) async {
    if (_done || !mounted) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final token = decoded['accessToken']?.toString() ?? '';
      final expiresAt = (decoded['expiresAtMs'] as num?)?.toInt();
      if (token.isEmpty) return;

      final cookies = await _readSpotifyCookies(_currentUrl);
      if (_done || !mounted) return;
      _finishWith(SpotifyLoginCapture(
        spDc: cookies.spDc,
        spKey: cookies.spKey,
        accessToken: token,
        expiresAtMs: expiresAt,
      ));
    } catch (_) {}
  }

  void _finishWith(SpotifyLoginCapture capture) {
    if (_done || !mounted) return;
    _done = true;
    _pollTimer?.cancel();
    Navigator.of(context).pop(capture);
  }

  Future<void> _clearSession() async {
    try {
      await _channel.invokeMethod<bool>('clearCookies');
    } catch (_) {
      try {
        await WebViewCookieManager().clearCookies();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _hasError = false;
      _isLoading = true;
    });
    await _controller.loadRequest(Uri.parse(SpotifyService.loginUrl));
    if (mounted) showToast(context, 'Cookies cleared — sign in again');
  }

  Future<void> _openManualEntry() async {
    final ok = await showSpotifyManualEntry(context, ref);
    if (ok == true && mounted && !_done) {
      _done = true;
      _pollTimer?.cancel();
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      appBar: AppBar(
        backgroundColor: NeuTheme.surface(context),
        foregroundColor: NeuTheme.onSurface(context),
        elevation: 0,
        title: Row(
          children: [
            const ServiceLogo(source: FlipSource.spotify, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Spotify',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context,
                          size: 15, weight: FontWeight.w700)),
                  Text('Secure Direct Sign In',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 11)),
                ],
              ),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            tooltip: 'Enter sp_dc token manually',
            icon: const Icon(Icons.key_rounded),
            onPressed: _openManualEntry,
          ),
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              setState(() {
                _hasError = false;
                _isLoading = true;
              });
              _controller.reload();
            },
          ),
          IconButton(
            tooltip: 'Clear cookies',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _clearSession,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading || (_progress > 0 && _progress < 100))
            LinearProgressIndicator(
              value:
                  _progress > 0 && _progress < 100 ? _progress / 100.0 : null,
              minHeight: 3,
              color: accent,
              backgroundColor: accent.withAlpha(40),
            ),
          Expanded(
            child: Stack(
              children: [
                WebViewWidget(controller: _controller),
                if (_hasError)
                  Container(
                    color: NeuTheme.background(context),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.error_outline_rounded,
                                size: 48, color: NeuTheme.error),
                            const SizedBox(height: 16),
                            Text(
                              _errorMessage ?? 'Check your internet connection',
                              textAlign: TextAlign.center,
                              style: NeuTheme.body(context),
                            ),
                            const SizedBox(height: 16),
                            NeuButton.accent(
                              onPressed: () {
                                setState(() {
                                  _hasError = false;
                                  _isLoading = true;
                                });
                                _controller.loadRequest(
                                    Uri.parse(SpotifyService.loginUrl));
                              },
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeuContainer(
                    borderRadius: NeuTheme.radiusMd,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    onTap: _openManualEntry,
                    child: Row(
                      children: [
                        Icon(Icons.key_rounded, size: 17, color: accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Having trouble signing in? Enter sp_dc token manually',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.caption(context, size: 12)
                                .copyWith(color: NeuTheme.onSurface(context)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Manual',
                          style: NeuTheme.body(context,
                              size: 12,
                              weight: FontWeight.w700,
                              color: accent),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.lock_outline_rounded,
                          size: 13,
                          color: NeuTheme.onSurfaceVariant(context)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Credentials go directly to Spotify. Flipside never sees your password.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
