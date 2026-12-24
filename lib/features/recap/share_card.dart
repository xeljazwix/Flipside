import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../core/models/music_models.dart';
import '../../core/recap/recap.dart';
import '../../core/theme/neumorphic_theme.dart';

/// The shape of a recap card.
enum RecapFormat {
  post('Post  4:5', Size(1080, 1350)),
  story('Story  9:16', Size(1080, 1920));

  const RecapFormat(this.label, this.size);
  final String label;
  final Size size;
}

/// The looks of a lyric card. The order is saved (`lyrics.shareDesign`).
enum LyricDesign {
  colour('Colour'),
  blurred('Blurred'),
  cover('Cover'),
  bigType('Big type'),
  sticker('Sticker');

  const LyricDesign(this.label);
  final String label;
}

const _white = Color(0xFFFFFFFF);
const _soft = Color(0xC0FFFFFF);
const kFallbackTone = Color(0xFF534AB7);

/// A picture to share, drawn on a fixed canvas: the preview on screen and the
/// exported PNG run the same code.
abstract class ShareCard {
  const ShareCard();

  Size get size;

  /// The cover it shows, and how large.
  String? get coverUrl;
  int get coverSize;

  void paint(Canvas canvas, ui.Image? cover);

  Future<Uint8List?> render() async {
    final cover = await loadCover();
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder, Offset.zero & size), cover);
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.round(), size.height.round());
    picture.dispose();
    cover?.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  /// The cover as a picture of its own (dispose it). Null when it cannot be
  /// loaded; the card then shows a plain box.
  Future<ui.Image?> loadCover() {
    final url = upscaleThumbnail(coverUrl, coverSize);
    if (url == null || url.isEmpty) return Future.value(null);
    final done = Completer<ui.Image?>();
    final stream = CachedNetworkImageProvider(url).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void finish(ui.Image? image) {
      stream.removeListener(listener);
      if (done.isCompleted) {
        image?.dispose();
      } else {
        done.complete(image);
      }
    }

    listener = ImageStreamListener(
      (info, _) {
        final image = info.image.clone();
        info.dispose();
        finish(image);
      },
      onError: (_, _) => finish(null),
    );
    stream.addListener(listener);
    return done.future.timeout(const Duration(seconds: 10), onTimeout: () => null);
  }
}

/// The main color of a cover; null when it cannot be read.
Future<Color?> coverTone(String? url) async {
  if (url == null) return null;
  try {
    final palette = await PaletteGenerator.fromImageProvider(
      ResizeImage(CachedNetworkImageProvider(url), width: 40, height: 40),
      maximumColorCount: 5,
    );
    return palette.dominantColor?.color;
  } catch (_) {
    return null;
  }
}

// Drawing helpers, in canvas pixels.

TextStyle _body(double size, FontWeight weight, {double spacing = 0, double height = 1.21}) =>
    TextStyle(
      fontFamily: NeuTheme.fontFamilyBody,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: spacing,
      height: height,
    );

TextStyle _display(double size, {double spacing = 0, double height = 1.15}) => TextStyle(
      fontFamily: NeuTheme.fontFamilyDisplay,
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: spacing,
      height: height,
    );

/// Right to left for text that starts in Arabic, Hebrew and their relatives.
TextDirection textDirectionOf(String text) {
  for (final r in text.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) return TextDirection.rtl;
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A) || (r >= 0xC0 && r <= 0x58F)) {
      return TextDirection.ltr;
    }
  }
  return TextDirection.ltr;
}

TextPainter _layout(String text, TextStyle style, Color color, double width,
        {int? lines = 1, TextAlign align = TextAlign.start}) =>
    TextPainter(
      text: TextSpan(text: text, style: style.copyWith(color: color)),
      textDirection: textDirectionOf(text),
      textAlign: align,
      maxLines: lines,
      ellipsis: lines == null ? null : '…',
    )..layout(minWidth: width, maxWidth: width);

double _width(String text, TextStyle style) {
  final p = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirectionOf(text),
    maxLines: 1,
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}

double _height(TextStyle style) => style.fontSize! * style.height!;

/// Draws one block of text and returns its height. [align] left keeps names in
/// one column whatever their script.
double _text(Canvas canvas, String text, TextStyle style, Offset at, double width, Color color,
    {int? lines = 1, TextAlign align = TextAlign.start}) {
  final p = _layout(text, style, color, math.max(1, width), lines: lines, align: align);
  p.paint(canvas, at);
  final h = p.height;
  p.dispose();
  return h;
}

/// The largest version of [style] that fits [text] in one line of [width].
TextStyle _fit(String text, TextStyle style, double width) {
  final w = _width(text, style);
  return w <= width ? style : style.copyWith(fontSize: (style.fontSize! * width / w).floorToDouble());
}

void _cover(Canvas canvas, ui.Image? image, Rect r, double radius, Color placeholder) {
  final shape = RRect.fromRectAndRadius(r, Radius.circular(radius));
  if (image == null) {
    canvas.drawRRect(shape, Paint()..color = placeholder);
    return;
  }
  canvas.save();
  canvas.clipRRect(shape);
  _imageOver(canvas, image, r, Paint()..filterQuality = FilterQuality.high);
  canvas.restore();
}

/// The middle of [image], covering [r].
void _imageOver(Canvas canvas, ui.Image image, Rect r, Paint paint) {
  final from = Size(image.width.toDouble(), image.height.toDouble());
  final fitted = applyBoxFit(BoxFit.cover, from, r.size);
  canvas.drawImageRect(image, Alignment.center.inscribe(fitted.source, Offset.zero & from), r, paint);
}

Color _darken(Color c, double t) => Color.lerp(c, const Color(0xFF000000), t)!;
Color _lighten(Color c, double t) => Color.lerp(c, _white, t)!;

/// Dark enough for white text.
Color _deep(Color c) {
  final light = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
  return light > 0.42 ? _darken(c, math.min(0.6, (light - 0.42) * 1.6 + 0.25)) : c;
}

class RecapCard extends ShareCard {
  final Recap recap;
  final RecapFormat format;
  const RecapCard(this.recap, this.format);

  bool get _story => format == RecapFormat.story;

  @override
  Size get size => format.size;
  @override
  String? get coverUrl => recap.topSongs.firstOrNull?.thumbnail;
  @override
  int get coverSize => _story ? 420 : 330;

  static Color tint(RecapKind kind) => switch (kind) {
        RecapKind.week => const Color(0xFF6741D9),
        RecapKind.month => const Color(0xFFC2255C),
        RecapKind.year => const Color(0xFFE8590C),
      };

  @override
  void paint(Canvas canvas, ui.Image? cover) {
    final r = recap;
    final w = size.width - 168, h = size.height;
    const x = 84.0;
    final gap = _story ? 52.0 : 56.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(_story ? 0 : 48)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0xFF16123A), tint(r.period.kind)],
          stops: const [0.1, 1],
        ).createShader(Offset.zero & size),
    );

    var y = _story ? 180.0 : 80.0;
    y += _text(canvas, 'MY ${r.period.kind.noun.toUpperCase()} IN MUSIC',
            _body(24, FontWeight.w700, spacing: 3.84), Offset(x, y), w, _soft) +
        10;
    final heading = r.period.label.toUpperCase();
    y += _text(canvas, heading, _fit(heading, _display(_story ? 60 : 52), w), Offset(x, y), w, _white);
    y += gap;

    final caption = _body(22, FontWeight.w700);
    final under = _body(30, FontWeight.w600);
    void minutes(double cx, double cy, double cw) {
      cy += _text(canvas, 'MINUTES LISTENED', caption, Offset(cx, cy), cw, _soft) + 4;
      final value = formatMinutes(r.listened);
      final big = _fit(value, _display(_story ? 150 : 132), cw);
      cy += _text(canvas, value, big, Offset(cx, cy), cw, _white) + 4;
      _text(canvas, '${countText(r.songs, 'song')} · ${countText(r.artistCount, 'artist')}', under,
          Offset(cx, cy), cw, _soft);
    }

    final columnH = _height(caption) + 4 + _height(_display(_story ? 150 : 132)) + 4 + _height(under);
    final side = coverSize.toDouble();
    _cover(canvas, cover, Rect.fromLTWH(x, y, side, side), _story ? 26 : 22, const Color(0x1FFFFFFF));
    if (_story) {
      y += side + 48;
      minutes(x, y, w);
      y += columnH;
    } else {
      minutes(x + side + 56, y + (side - columnH) / 2, w - side - 56);
      y += math.max(side, columnH);
    }
    y += gap;

    final typeStyle = _display(46);
    final footH = _height(caption) + 6 + _height(typeStyle);
    final footY = h - (_story ? 170 : 72) - footH;
    final mark = _display(30);
    final markW = _width('FLIPSIDE', mark) + 2;
    final typeW = w - markW - 20;
    _text(canvas, 'LISTENING TYPE', caption, Offset(x, footY), typeW, _soft);
    final type = r.type.name.toUpperCase();
    _text(canvas, type, _fit(type, typeStyle, typeW), Offset(x, footY + _height(caption) + 6), typeW,
        _white);
    _text(canvas, 'FLIPSIDE', mark, Offset(x + w - markW, footY + footH - _height(mark)), markW, _soft);

    final songs = [for (final s in r.topSongs.take(5)) s.title];
    final artists = [for (final a in r.topArtists.take(5)) a.name];
    final number = _display(40), name = _body(42, FontWeight.w700);
    final rowH = math.max(_height(number), _height(name));
    final rows = math.max(songs.length, artists.length);
    // Rows close up when the space for five is short.
    final room = footY - gap / 2 - y - _height(caption);
    final rowGap =
        rows == 0 ? 30.0 : ((room - rows * rowH) / rows).clamp(8.0, 30.0);
    final listH = _height(caption) + rows * (rowH + rowGap);
    final listY = _story ? y + math.max(0, (footY - gap - y - listH) / 2) : y;
    void list(String title, List<String> names, double lx, double lw) {
      var ly = listY + _text(canvas, title, caption, Offset(lx, listY), lw, _soft) + rowGap;
      for (final (i, n) in names.indexed) {
        _text(canvas, '${i + 1}', number, Offset(lx, ly + (rowH - _height(number)) / 2), 62,
            i == 0 ? _white : _soft);
        _text(canvas, n, name, Offset(lx + 62, ly + (rowH - _height(name)) / 2), lw - 62, _white,
            align: TextAlign.left);
        ly += rowH + rowGap;
      }
    }

    list('TOP SONGS', songs, x, w / 2);
    list('TOP ARTISTS', artists, x + w / 2 + 40, w / 2 - 40);
  }
}

class LyricCard extends ShareCard {
  final FlipTrack track;
  final List<String> lines;
  final LyricDesign design;
  final Color tone;
  const LyricCard(this.track, this.lines, this.design, this.tone);

  @override
  Size get size => const Size(1080, 1920);
  @override
  String? get coverUrl => design == LyricDesign.bigType ? null : track.thumbnailUrl;
  @override
  int get coverSize => switch (design) {
        LyricDesign.cover => 860,
        LyricDesign.colour => 240,
        _ => 200,
      };

  static const _lineSpacing = 1.14;

  /// Smaller type for more words.
  static double sizeFor(List<String> lines, double largest) {
    final chars = lines.fold(0, (n, l) => n + l.length);
    return largest *
        (chars <= 50
            ? 1
            : chars <= 110
                ? 0.84
                : chars <= 180
                    ? 0.7
                    : 0.6);
  }

  static double bigTypeSize(int chars) => chars <= 24
      ? 132
      : chars <= 48
          ? 108
          : chars <= 90
              ? 86
              : chars <= 150
                  ? 68
                  : 56;

  TextStyle _lyric(double size) => _body(size, FontWeight.w700, height: _lineSpacing);

  double _linesHeight(double size, double w) {
    var h = 0.0;
    for (final (i, l) in lines.indexed) {
      final p = _layout(l, _lyric(size), _white, w, lines: null);
      h += p.height + (i > 0 ? size * 0.32 : 0);
      p.dispose();
    }
    return h;
  }

  void _drawLines(Canvas canvas, double size, Offset at, double w, {bool centre = false}) {
    var y = at.dy;
    for (final l in lines) {
      y += _text(canvas, l, _lyric(size), Offset(at.dx, y), w, _white,
              lines: null, align: centre ? TextAlign.center : TextAlign.start) +
          size * 0.32;
    }
  }

  /// Cover, title and artist in a row. Returns its width; draws only with a
  /// [canvas].
  double _song(Canvas? canvas, ui.Image? cover, Offset at, double maxW, double side, double radius,
      double size) {
    final title = _body(size, FontWeight.w700), artist = _body(size * 0.82, FontWeight.w600);
    final textX = side * 1.28;
    final textW = math.min(maxW - textX,
        math.max(_width(track.title, title), _width(track.artistName, artist)) + 2);
    if (canvas != null) {
      _cover(canvas, cover, at & Size(side, side), radius, const Color(0x26FFFFFF));
      final h = _height(title) + 4 + _height(artist);
      final y = at.dy + (side - h) / 2;
      _text(canvas, track.title, title, Offset(at.dx + textX, y), textW, _white, align: TextAlign.left);
      _text(canvas, track.artistName, artist, Offset(at.dx + textX, y + _height(title) + 4), textW,
          _soft, align: TextAlign.left);
    }
    return textX + textW;
  }

  static final _mark = _display(28, spacing: 3.36);

  void _drawMark(Canvas canvas, double x, double bottom, Color color) => _text(
      canvas, 'FLIPSIDE', _mark, Offset(x, bottom - _height(_mark)), _width('FLIPSIDE', _mark) + 4, color);

  @override
  void paint(Canvas canvas, ui.Image? cover) {
    final w = size.width, h = size.height;
    final page = Offset.zero & size;
    void fill(Color c) => canvas.drawRect(page, Paint()..color = c);

    switch (design) {
      case LyricDesign.colour:
        fill(_deep(tone));
        const x = 96.0;
        final width = w - 192;
        _song(canvas, cover, const Offset(x, 220), width, 120, 20, 40);
        const top = 340.0;
        final bottom = h - 200 - _height(_mark);
        final s = sizeFor(lines, 84);
        _drawLines(canvas, s,
            Offset(x, top + math.max(0, (bottom - top - _linesHeight(s, width)) / 2)), width);
        _drawMark(canvas, x, h - 200, _soft);
      case LyricDesign.blurred:
        if (cover != null) {
          canvas.save();
          canvas.clipRect(page);
          _imageOver(
            canvas,
            cover,
            page.inflate(160),
            Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 80, sigmaY: 80, tileMode: TileMode.clamp),
          );
          canvas.restore();
        } else {
          fill(const Color(0xFF26215C));
        }
        fill(const Color(0x8C05050C));
        final s = sizeFor(lines, 80);
        _drawLines(canvas, s, Offset(96, (h - _linesHeight(s, w - 192)) / 2), w - 192, centre: true);
        final inner = _song(null, null, Offset.zero, 798, 96, 18, 34);
        final pill = Size(math.min(860, inner + 62), 140);
        final at = Offset((w - pill.width) / 2, h - 230 - pill.height);
        canvas.drawRRect(RRect.fromRectAndRadius(at & pill, const Radius.circular(36)),
            Paint()..color = const Color(0x66000000));
        _song(canvas, cover, at + const Offset(22, 22), pill.width - 62, 96, 18, 34);
      case LyricDesign.cover:
        fill(_darken(tone, 0.82));
        const x = 110.0;
        final width = w - 220;
        _cover(canvas, cover, const Rect.fromLTWH(x, 200, 860, 860), 36, const Color(0x1AFFFFFF));
        var y = 1100.0;
        y += _text(canvas, '${isolated(track.title)} · ${isolated(track.artistName)}', _body(34, FontWeight.w600),
            Offset(x, y), width, _soft);
        final bottom = h - 190 - _height(_mark);
        final s = sizeFor(lines, 64);
        _drawLines(canvas, s,
            Offset(x, y + math.max(0, (bottom - y - _linesHeight(s, width)) / 2)), width);
        _drawMark(canvas, x, h - 190, _soft);
      case LyricDesign.bigType:
        final ink = _darken(tone, 0.72);
        fill(_lighten(tone, 0.86));
        const x = 96.0;
        final width = w - 192;
        final text = lines.join(' ').toUpperCase();
        final credit = _body(32, FontWeight.w600);
        final creditY = h - 200 - math.max(_height(credit), _height(_mark));
        var style = _display(bigTypeSize(text.length), height: 1.04);
        // A long word must not be cut in two by the wide display type.
        for (final word in text.split(' ')) {
          style = _fit(word, style, width);
        }
        final p = _layout(text, style, ink, width, lines: 12);
        p.paint(canvas, Offset(x, 220 + math.max(0, (creditY - 220 - p.height) / 2)));
        p.dispose();
        final markW = _width('FLIPSIDE', _mark) + 4;
        _drawMark(canvas, x + width - markW, h - 200, ink);
        _text(canvas, '${isolated(track.title)} — ${isolated(track.artistName)}', credit,
            Offset(x, h - 200 - _height(credit)), width - markW - 24, ink, align: TextAlign.left);
      case LyricDesign.sticker:
        // No background: the PNG stays see-through around the card.
        const cardW = 880.0, inner = cardW - 120;
        final s = sizeFor(lines, 60);
        final cardH = 252 + _linesHeight(s, inner);
        final at = Offset((w - cardW) / 2, (h - cardH) / 2);
        canvas.drawRRect(
            RRect.fromRectAndRadius(at & Size(cardW, cardH), const Radius.circular(52)),
            Paint()..color = _deep(tone));
        _song(canvas, cover, at + const Offset(60, 56), inner, 96, 18, 34);
        _drawLines(canvas, s, at + const Offset(60, 188), inner);
    }
  }
}

/// [card] on screen, scaled to fit. The cover is loaded once per picture.
class ShareCardView extends StatefulWidget {
  final ShareCard card;
  const ShareCardView(this.card, {super.key});

  @override
  State<ShareCardView> createState() => _ShareCardViewState();
}

class _ShareCardViewState extends State<ShareCardView> {
  ui.Image? _cover;
  String? _key;

  String get _wanted => '${widget.card.coverUrl}|${widget.card.coverSize}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ShareCardView old) {
    super.didUpdateWidget(old);
    if (_key != _wanted) _load();
  }

  Future<void> _load() async {
    final key = _key = _wanted;
    final image = await widget.card.loadCover();
    if (!mounted || key != _key) {
      image?.dispose();
      return;
    }
    final old = _cover;
    setState(() => _cover = image);
    old?.dispose();
  }

  @override
  void dispose() {
    _cover?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FittedBox(
        child: RepaintBoundary(
          child: CustomPaint(size: widget.card.size, painter: _CardPainter(widget.card, _cover)),
        ),
      );
}

class _CardPainter extends CustomPainter {
  final ShareCard card;
  final ui.Image? cover;
  const _CardPainter(this.card, this.cover);

  @override
  void paint(Canvas canvas, Size size) => card.paint(canvas, cover);

  @override
  bool shouldRepaint(_CardPainter old) => old.card != card || old.cover != cover;
}
