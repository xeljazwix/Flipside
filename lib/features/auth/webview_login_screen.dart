import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/yt_session.dart';
import '../../core/support/platform.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';

/// Loads Google's ServiceLogin with `continue=music.youtube.com`, then reads
/// the cookie jar through a native channel (so HttpOnly cookies are included)
/// and `VISITOR_DATA`, `DATASYNC_ID` and `SESSION_INDEX` from the page's
/// `ytcfg`. Pops with a [LoginCapture]; the caller validates it.
///
/// The WebView keeps its default user agent: Google accepts the stock Android
/// WebView here, and spoofing a desktop browser makes the session look
/// inconsistent. iOS's web view has to name Safari ([kIPhoneSafari]).
class WebViewLoginScreen extends StatefulWidget {
  const WebViewLoginScreen({super.key});

  @override
  State<WebViewLoginScreen> createState() => _WebViewLoginScreenState();
}

class _WebViewLoginScreenState extends State<WebViewLoginScreen> {
  static const _loginUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F';
  static const _channel = MethodChannel('com.flipside/auth');

  late final WebViewController _controller;
  bool _isLoading = true;
  bool _isCompleting = false;
  bool _hasError = false;
  bool _done = false;
  bool _capturing = false;
  int _progress = 0;
  String? _errorMessage;
  String? _currentUrl;
  Timer? _pollTimer;

  /// Attempts on music.youtube.com where the cookie was present but ytcfg
  /// had no visitor data yet (page still booting).
  int _missingConfigAttempts = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(onIPhone ? kIPhoneSafari : null)
      ..setNavigationDelegate(
        NavigationDelegate(
          // iOS also asks about frames inside the page.
          onNavigationRequest: (request) => !request.isMainFrame || _isAllowedUrl(request.url)
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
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
          },
          onPageFinished: (url) {
            _currentUrl = url;
            debugPrint('[Login] finished: ${Uri.tryParse(url)?.host}');
            if (mounted) setState(() => _isLoading = false);
            if (_isYouTubeDomain(url)) _tryCapture();
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null) {
              _currentUrl = url;
              if (_isYouTubeDomain(url)) _tryCapture();
            }
          },
          onWebResourceError: (error) {
            // iOS reports a load replaced by the next one (a redirect, a
            // refresh) as an error too; the page is fine.
            if (onIPhone && const {-999, 102}.contains(error.errorCode)) return;
            if ((error.isForMainFrame ?? false) && mounted) {
              setState(() {
                _isLoading = false;
                _hasError = true;
                _errorMessage = error.description;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_loginUrl));

    // music.youtube.com is a single-page app: after sign-in it may redirect
    // or finish hydrating ytcfg after onPageFinished, so poll the live URL
    // and cookie jar until captured.
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_done || !mounted) return;
      final liveUrl = await _controller.currentUrl().catchError((_) => null);
      final url = liveUrl ?? _currentUrl;
      if (url != null) {
        _currentUrl = url;
        if (_isYouTubeDomain(url)) await _tryCapture();
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  static final _countryGoogle = RegExp(r'^(accounts|consent|www)\.google\.[a-z.]{2,6}$');

  bool _isAllowedUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme == 'about') return true;
    if (uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host == 'google.com' ||
        host.endsWith('.google.com') ||
        host.endsWith('.gstatic.com') ||
        host.endsWith('.googleusercontent.com') ||
        _countryGoogle.hasMatch(host);
  }

  bool _isMusicPage(String url) =>
      Uri.tryParse(url)?.host.toLowerCase() == 'music.youtube.com';

  bool _isYouTubeDomain(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'music.youtube.com' ||
        host == 'www.youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'accounts.youtube.com';
  }

  Future<String> _cookiesFor(String url) async {
    try {
      return await _channel.invokeMethod<String>('getCookies', {'url': url}) ??
          '';
    } catch (e) {
      debugPrint('[Login] cookie read error: $e');
      return '';
    }
  }

  Future<Map<String, String?>> _readYtConfig() async {
    const js = '''
(function () {
  var c = (window.ytcfg && window.ytcfg.data_) ||
          (window.yt && window.yt.config_) || {};
  var s = c.SESSION_INDEX;
  return JSON.stringify({
    v: c.VISITOR_DATA || null,
    d: c.DATASYNC_ID || null,
    s: (s === undefined || s === null) ? null : String(s)
  });
})();
''';
    try {
      final raw = await _controller.runJavaScriptReturningResult(js);
      var text = raw.toString();
      // Android returns the JSON string itself JSON-encoded.
      if (text.startsWith('"')) text = jsonDecode(text) as String;
      final map = jsonDecode(text);
      if (map is! Map) return const {};
      return {
        'visitorData': map['v']?.toString(),
        'dataSyncId': map['d']?.toString(),
        'authUser': map['s']?.toString(),
      };
    } catch (e) {
      debugPrint('[Login] ytcfg read failed: $e');
      return const {};
    }
  }

  Future<void> _tryCapture() async {
    if (_done || _capturing || !mounted) return;
    _capturing = true;
    try {
      final cookie = await _cookiesFor('https://music.youtube.com');
      if (YTSession.sapisidFromCookie(cookie) == null) {
        debugPrint('[Login] on YouTube domain but no auth cookie yet');
        return;
      }

      if (mounted && !_isCompleting) {
        setState(() => _isCompleting = true);
      }

      // Only read ytcfg when actually on music.youtube.com; if Google landed
      // on another YouTube domain with SAPISID already set, give it 2 ticks
      // to finish redirecting or proceed with cookie alone.
      final onMusic = _currentUrl != null && _isMusicPage(_currentUrl!);
      final cfg = onMusic ? await _readYtConfig() : const <String, String?>{};
      final visitorData = YTSession.sanitizeVisitorData(cfg['visitorData']);
      if (visitorData == null && ++_missingConfigAttempts < 2) {
        debugPrint('[Login] cookie ok, waiting for ytcfg '
            '(attempt $_missingConfigAttempts)');
        return;
      }
      if (_done || !mounted) return;

      _done = true;
      _pollTimer?.cancel();
      debugPrint('[Login] captured session: cookie ${cookie.length} chars, '
          'visitorData=${visitorData != null}, '
          'dataSyncId=${cfg['dataSyncId'] != null}, authUser=${cfg['authUser']}');
      Navigator.of(context).pop(
        LoginCapture(
          cookie: cookie,
          visitorData: visitorData,
          dataSyncId: cfg['dataSyncId'],
          authUser: YTSession.sanitizeAuthUser(cfg['authUser']),
        ),
      );
    } finally {
      _capturing = false;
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
        title: Text('Connect YouTube Account',
            style: NeuTheme.body(context, size: 16, weight: FontWeight.w700)),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              setState(() {
                _hasError = false;
                _isLoading = true;
              });
              _controller.reload();
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading || (_progress > 0 && _progress < 100))
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                value: _progress > 0 && _progress < 100 ? _progress / 100.0 : null,
                minHeight: 3,
                color: accent,
                backgroundColor: accent.withAlpha(40),
              ),
            ),
          if (_isCompleting)
            Container(
              color: Colors.black.withAlpha(110),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: NeuContainer(
                    borderRadius: NeuTheme.radiusLg,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: accent),
                        const SizedBox(height: 16),
                        Text('Completing sign-in...',
                            style: NeuTheme.body(context, size: 15, weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_hasError)
            Container(
              color: NeuTheme.background(context),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.error_outline_rounded, size: 48, color: NeuTheme.error),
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
                          _controller.reload();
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
    );
  }
}
