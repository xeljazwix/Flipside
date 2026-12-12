import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/sonar/sonar_chat.dart';
import '../../../core/sonar/sonar_models.dart';
import '../../../core/sonar/sonar_settings.dart';
import '../../../core/sonar/sonar_store.dart';
import '../../../core/sonar/sonar_wire.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/glass.dart';
import '../../../core/ui/kit/liquid.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/kit/sonar_orb.dart';
import '../../../core/ui/kit/toast.dart';
import '../../../core/ui/screen_shape.dart';
import '../../../core/ui/widgets/global_player_overlay.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../../core/ui/widgets/neu_text_field.dart';
import '../../recognize/recognize_page.dart';
import '../widgets/sonar_message.dart';
import '../widgets/sonar_sheets.dart';

/// Sonar, the music assistant: one chat at a time, with the saved chats a
/// tap away. The message bar floats above the nav and mini player (or the
/// keyboard), and the conversation scrolls under it and under the top bar.
class SonarScreen extends ConsumerStatefulWidget {
  const SonarScreen({super.key});

  @override
  ConsumerState<SonarScreen> createState() => _SonarScreenState();
}

class _SonarScreenState extends ConsumerState<SonarScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _hasText = false;
  double _composerH = 60;

  final _attached = <Uint8List>[];

  bool _saving = false;

  // Picked images are scaled down to this size (the providers scale larger
  // ones down anyway) and must stay under this many bytes.
  static const _maxSide = 1600.0;
  static const _maxBytes = 4500000;

  static const _ideas = [
    'Songs that feel like a night drive in the rain',
    'Where do I start with Radiohead?',
    'Find me something new, based on what I like',
    'Underrated 90s hip hop albums',
  ];

  @override
  void initState() {
    super.initState();
    _input.addListener(() {
      final has = _input.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toLatest() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(0, duration: NeuTheme.animSlow, curve: NeuTheme.animCurve);
  }

  Future<void> _send([String? text]) async {
    final s = ref.read(sonarSettingsProvider);
    if (s.loaded && !s.ready) {
      showSonarKeySheet(s.provider);
      return;
    }
    final t = (text ?? _input.text).trim();
    final images = text == null ? List.of(_attached) : const <Uint8List>[];
    if ((t.isEmpty && images.isEmpty) || !s.ready) return;
    if (ref.read(sonarChatProvider).busy || _saving) return;
    HapticFeedback.selectionClick();
    final names = <String>[];
    if (images.isNotEmpty) {
      setState(() => _saving = true);
      for (final b in images) {
        try {
          if (await SonarImageStore.instance.save(b) case final n?) names.add(n);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _saving = false);
      if (names.length < images.length) {
        showToast(context, "Couldn't keep the image to send it", error: true);
        return;
      }
    }
    if (text == null) {
      _input.clear();
      setState(_attached.clear);
    }
    ref.read(sonarChatProvider.notifier).send(t, images: names);
    _toLatest();
  }

  /// Adds images from the photos or the camera. Only for models that see
  /// images; others explain why not.
  Future<void> _attach({required bool sees}) async {
    final s = ref.read(sonarSettingsProvider);
    if (s.loaded && !s.ready) {
      showSonarKeySheet(s.provider);
      return;
    }
    if (!sees) {
      showToast(context, "${s.activeModel} can't see images. Pick a model that can in the model list.",
          icon: Icons.hide_image_outlined);
      return;
    }
    final room = SonarImages.perMessage - _attached.length;
    if (room <= 0) {
      showToast(context, 'Up to ${SonarImages.perMessage} images in one message');
      return;
    }
    HapticFeedback.selectionClick();
    final camera = await showNeuSheet<bool>((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            SheetAction(
              icon: Icons.photo_library_outlined,
              label: room > 1 ? 'Choose photos' : 'Choose a photo',
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            SheetAction(
              icon: Icons.photo_camera_outlined,
              label: 'Take a photo',
              onTap: () => Navigator.of(ctx).pop(true),
            ),
            const SizedBox(height: 10),
          ],
        ));
    if (camera == null || !mounted) return;
    final picker = ImagePicker();
    final List<XFile> files;
    try {
      files = camera
          ? [
              ?await picker.pickImage(
                source: ImageSource.camera,
                maxWidth: _maxSide,
                maxHeight: _maxSide,
                imageQuality: 85,
              ),
            ]
          : await picker.pickMultiImage(
              maxWidth: _maxSide,
              maxHeight: _maxSide,
              imageQuality: 85,
              limit: room,
            );
    } catch (_) {
      if (mounted) {
        showToast(context, camera ? "Couldn't open the camera" : "Couldn't open your photos", error: true);
      }
      return;
    }
    final add = <Uint8List>[];
    var skipped = 0;
    for (final f in files.take(room)) {
      try {
        final bytes = await f.readAsBytes();
        if (SonarImages.mimeOf(bytes) == null || bytes.length > _maxBytes) {
          skipped++;
        } else {
          add.add(bytes);
        }
      } catch (_) {
        skipped++;
      }
    }
    if (!mounted) return;
    if (add.isNotEmpty) setState(() => _attached.addAll(add));
    if (skipped > 0) {
      showToast(
        context,
        skipped == 1
            ? "That image can't be sent: use a JPEG, PNG or WebP under 4.5 MB"
            : "$skipped images can't be sent: use JPEG, PNG or WebP under 4.5 MB",
        error: true,
      );
    }
  }

  void _flipMode(BuildContext anchor) {
    final s = ref.read(sonarSettingsProvider);
    final next = s.mode == SonarMode.fast ? SonarMode.thinking : SonarMode.fast;
    HapticFeedback.selectionClick();
    ref.read(sonarSettingsProvider.notifier).setMode(next);
    showAnchoredToast(
      anchor,
      next == SonarMode.fast ? 'Fast: quick answers, no thinking' : 'Thinking: reasons before answering',
      icon: next == SonarMode.fast ? Icons.bolt_rounded : Icons.psychology_outlined,
    );
  }

  void _messageActions(SonarMessage m, {required bool last}) {
    final n = ref.read(sonarChatProvider.notifier);
    showSonarMessageActions(
      m,
      onRegenerate: !m.isUser && last ? n.regenerate : null,
      onDelete: () => n.deleteMessage(m.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(sonarChatProvider);
    final s = ref.watch(sonarSettingsProvider);
    final chat = st.current;
    final messages = chat?.messages ?? const <SonarMessage>[];
    final top = MediaQuery.paddingOf(context).top;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // Whether the model in use sees images (from its model list, else
    // guessed from its id).
    final models = s.ready ? ref.watch(sonarModelsProvider(s.provider)).valueOrNull : null;
    final sees = models?.where((m) => m.id == s.activeModel).firstOrNull?.vision ??
        SonarCaps.vision(s.provider, s.activeModel);

    // A different chat opens at its latest message.
    ref.listen(sonarChatProvider.select((x) => x.currentId), (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });
    });

    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      resizeToAvoidBottomInset: false,
      body: _ownScrolling(ValueListenableBuilder<double>(
        valueListenable: chromeClearance,
        builder: (context, clearance, _) {
          final chrome = clearance > 0 ? clearance : 100.0;
          final barBottom = math.max(keyboard + 8, chrome + 10);
          final contentBottom = barBottom + _composerH + 14;
          final contentTop = top + 92;

          return Stack(
            children: [
              if (messages.isEmpty)
                Positioned.fill(
                  top: contentTop,
                  bottom: contentBottom,
                  child: st.loaded && s.loaded ? _empty(context, s) : const SizedBox.shrink(),
                )
              else
                Positioned.fill(
                  child: ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(18, contentTop, 18, contentBottom),
                    itemCount: messages.length,
                    itemBuilder: (context, i) {
                      final m = messages[messages.length - 1 - i];
                      final last = i == 0;
                      final child = m.isUser
                          ? SonarUserBubble(
                              message: m,
                              onLongPress: () => _messageActions(m, last: last),
                            )
                          : SonarAnswer(
                              message: m,
                              live: last && st.busy,
                              phase: st.phase,
                              last: last,
                              activity: st.activity,
                              onRetry: ref.read(sonarChatProvider.notifier).regenerate,
                              onLongPress: () => _messageActions(m, last: last),
                            );
                      return Padding(
                        key: ValueKey(m.id),
                        padding: EdgeInsets.only(top: m.isUser ? 18 : 12, bottom: 6),
                        child: FadeSlideIn(child: child),
                      );
                    },
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _TopBar(top: top, settings: s, glass: messages.isNotEmpty, canStartNew: chat != null),
              ),
              AnimatedPositioned(
                duration: NeuTheme.animFast,
                curve: NeuTheme.animCurve,
                left: 14,
                right: 14,
                bottom: barBottom,
                child: _Measured(
                  onHeight: (h) {
                    if (mounted && (h - _composerH).abs() > 0.5) setState(() => _composerH = h);
                  },
                  child: _Composer(
                    controller: _input,
                    focus: _focus,
                    ready: s.ready || !s.loaded,
                    busy: st.busy,
                    canSend: (_hasText || _attached.isNotEmpty) && !_saving,
                    onSend: _send,
                    onStop: ref.read(sonarChatProvider.notifier).stop,
                    images: _attached,
                    sees: sees,
                    onAttach: () => _attach(sees: sees),
                    onRemoveImage: (i) {
                      HapticFeedback.selectionClick();
                      setState(() => _attached.removeAt(i));
                    },
                    onListen: (anchor) {
                      HapticFeedback.selectionClick();
                      _focus.unfocus();
                      showRecognize(inChat: true, from: anchor);
                    },
                    mode: s.mode,
                    onMode: _flipMode,
                  ),
                ),
              ),
            ],
          );
        },
      )),
    );
  }

  /// Keeps the page's scrolling to itself: this page always has the slim
  /// nav (see `GlobalPlayerOverlay`), whatever the chat does. The chat runs
  /// bottom-up, so its scrolling would read backwards anyway.
  static Widget _ownScrolling(Widget child) =>
      NotificationListener<ScrollNotification>(onNotification: (_) => true, child: child);

  Widget _empty(BuildContext context, SonarSettings s) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FadeSlideIn(child: SonarOrb(size: 128)),
            const SizedBox(height: 22),
            FadeSlideIn(
              index: 1,
              child: Text(
                s.ready ? 'What are we listening to?' : 'Meet Sonar',
                textAlign: TextAlign.center,
                style: NeuTheme.body(context, size: 21, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 6),
            FadeSlideIn(
              index: 2,
              child: Text(
                s.ready
                    ? 'Ask for songs, a mood, an album to start with, or a playlist idea.'
                    : 'Your music assistant. It finds songs, albums and playlists for any mood.',
                textAlign: TextAlign.center,
                style: NeuTheme.caption(context, size: 14),
              ),
            ),
            const SizedBox(height: 22),
            if (!s.ready)
              const FadeSlideIn(index: 3, child: SonarSetupCard())
            else
              for (var i = 0; i < _ideas.length; i++)
                FadeSlideIn(
                  index: 3 + i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: NeuContainer(
                      borderRadius: 20,
                      distance: 3,
                      intensity: 0.85,
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                      onTap: () => _send(_ideas[i]),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _ideas[i],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NeuTheme.body(context, size: 14, weight: FontWeight.w500),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.north_east_rounded, size: 18, color: NeuTheme.onSurfaceVariant(context)),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Title, the model in use (tap to change), saved chats and a new chat.
/// Turns to glass once there is a conversation to scroll under it.
class _TopBar extends StatelessWidget {
  final double top;
  final SonarSettings settings;
  final bool glass;
  final bool canStartNew;

  const _TopBar({
    required this.top,
    required this.settings,
    required this.glass,
    required this.canStartNew,
  });

  @override
  Widget build(BuildContext context) {
    final muted = NeuTheme.onSurfaceVariant(context);
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(20, top + 12, 14, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('SONAR', style: NeuTheme.display(context, size: 26)),
                const SizedBox(height: 3),
                Pressable(
                  onTap: showSonarModelPicker,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          '${settings.provider.label} · ${settings.activeModel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 12.5),
                        ),
                      ),
                      Icon(Icons.expand_more_rounded, size: 18, color: muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          LiquidScope(
            target: LiquidTarget.sonar,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NeuIconButton(
                  icon: Icons.history_rounded,
                  size: 42,
                  tooltip: 'Chats',
                  onPressed: showSonarHistory,
                ),
                const SizedBox(width: 10),
                Consumer(
                  builder: (context, ref, _) => NeuIconButton(
                    icon: Icons.add_comment_outlined,
                    size: 42,
                    tooltip: 'New chat',
                    onPressed: canStartNew ? ref.read(sonarChatProvider.notifier).newChat : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(end: glass ? 1 : 0),
      duration: NeuTheme.animDuration,
      curve: NeuTheme.animCurve,
      builder: (context, t, _) {
        if (t <= 0.01) return bar;
        return Consumer(
          builder: (context, ref, frosted) {
            if (!ref.watch(liquidTargetProvider(LiquidTarget.sonar))) return frosted!;
            // Liquid glass: the top corners follow the screen's own corners,
            // the bottom edge stays straight.
            final r = ScreenShape.cornerRadius > 0 ? ScreenShape.cornerRadius : 28.0;
            return LiquidPanel(
              radius: r,
              bottomRadius: 0,
              // Light pages: denser and more frosted, so the list scrolling
              // under the bar does not show through as dark text.
              tint: (NeuTheme.isDark(context) ? 0.28 : 0.5) * t,
              blur: NeuTheme.isDark(context) ? 3 : 5,
              visibility: t,
              child: bar,
            );
          },
          child: Glass(
            radius: 0,
            border: false,
            opacity: 0.8 * t,
            sigma: 16 * t,
            liquid: LiquidTarget.sonar,
            child: bar,
          ),
        );
      },
    );
  }
}

/// The message bar: a glass pill with an image button, the text field and a
/// send button that turns into stop while Sonar answers. Attached images
/// show above it.
class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final bool ready;
  final bool busy;
  final bool canSend;
  final void Function([String? text]) onSend;
  final VoidCallback onStop;
  final List<Uint8List> images;

  final bool sees;
  final VoidCallback onAttach;
  final ValueChanged<int> onRemoveImage;

  /// Listens for a song nearby (the orb grows out of the button whose
  /// context is given); the match is sent to the chat.
  final ValueChanged<BuildContext> onListen;

  final SonarMode mode;
  final ValueChanged<BuildContext> onMode;

  const _Composer({
    required this.controller,
    required this.focus,
    required this.ready,
    required this.busy,
    required this.canSend,
    required this.onSend,
    required this.onStop,
    required this.images,
    required this.sees,
    required this.onAttach,
    required this.onRemoveImage,
    required this.onListen,
    required this.mode,
    required this.onMode,
  });

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Glass(
      radius: 28,
      opacity: 0.72,
      sigma: 22,
      liquid: LiquidTarget.sonar,
      padding: const EdgeInsets.all(6),
      child: LiquidScope(
        target: LiquidTarget.sonar,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              alignment: Alignment.bottomLeft,
              child: images.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : SizedBox(
                      height: 78,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                        itemCount: images.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, i) => Stack(
                          clipBehavior: Clip.none,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.memory(
                                images[i],
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                                cacheWidth: (64 * dpr).round(),
                                gaplessPlayback: true,
                              ),
                            ),
                            Positioned(
                              top: -7,
                              right: -7,
                              child: Pressable(
                                onTap: () => onRemoveImage(i),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.black.withAlpha(170),
                                  ),
                                  child: Icon(Icons.close_rounded, size: 15, color: Colors.white.withAlpha(235)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Only the icon dims when the model can't see images: an
                // opacity layer over the button breaks liquid glass.
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(
                    end: NeuTheme.onSurface(context).withAlpha(sees && ready ? 255 : 100),
                  ),
                  duration: NeuTheme.animFast,
                  builder: (context, c, _) => NeuIconButton(
                    icon: Icons.add_photo_alternate_outlined,
                    size: 46,
                    iconColor: c,
                    tooltip: 'Add an image',
                    onPressed: onAttach,
                  ),
                ),
                const SizedBox(width: 6),
                // The button swaps its own icon (scaled in), so the disc
                // itself never fades.
                Builder(
                  builder: (anchor) => NeuIconButton(
                    icon: mode == SonarMode.fast ? Icons.bolt_rounded : Icons.psychology_outlined,
                    size: 46,
                    tooltip: mode == SonarMode.fast ? 'Fast mode' : 'Thinking mode',
                    onPressed: ready ? () => onMode(anchor) : null,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: NeuTextField(
                    controller: controller,
                    focusNode: focus,
                    hintText: !ready
                        ? 'Add an API key to start'
                        : images.isEmpty
                            ? 'Ask Sonar'
                            : 'Ask about the image',
                    minLines: 1,
                    maxLines: 5,
                    borderRadius: 22,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    textCapitalization: TextCapitalization.sentences,
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedSwitcher(
                  duration: NeuTheme.animFast,
                  transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                  // With nothing to send, the button listens for a song.
                  child: Builder(
                    key: ValueKey(busy ? 'stop' : canSend || !ready ? 'send' : 'listen'),
                    builder: (anchor) => NeuIconButton(
                    icon: busy
                        ? Icons.stop_rounded
                        : canSend || !ready
                            ? Icons.arrow_upward_rounded
                            : Icons.mic_none_rounded,
                    size: 46,
                    isAccent: true,
                    tooltip: busy
                        ? 'Stop'
                        : canSend || !ready
                            ? 'Send'
                            : 'Recognize a song',
                    onPressed: busy
                        ? onStop
                        : canSend || !ready
                            ? () => onSend()
                            : () => onListen(anchor),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Reports its child's height after layout (the message bar grows with
/// its text, and the conversation keeps clear of it).
class _Measured extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onHeight;
  const _Measured({required this.onHeight, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  ValueChanged<double> onHeight;
  double? _last;

  _RenderMeasured(this.onHeight);

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}
