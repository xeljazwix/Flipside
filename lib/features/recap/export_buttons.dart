import 'package:flutter/material.dart';

import '../../core/files/image_export.dart';
import '../../core/support/app_info.dart';
import '../../core/ui/kit/toast.dart';
import 'share_card.dart';

/// Renders [card] and saves it to Photos, copies it or opens the share sheet.
/// [what] names it in messages ("Lyric card").
class CardExport {
  CardExport(this.context, this.card, {required this.what, required this.fileName});

  final BuildContext context;
  final ShareCard card;
  final String what;
  final String fileName;

  static bool _busy = false;

  Future<void> _run(Future<void> Function(ShareCard card) work) async {
    if (_busy) return;
    _busy = true;
    try {
      await work(card);
    } finally {
      _busy = false;
    }
  }

  void _say(String text, {bool error = false, IconData? icon}) {
    if (context.mounted) showToast(context, text, error: error ? true : null, icon: icon);
  }

  Future<void> save() => _run((card) async {
        final png = await card.render();
        final r = png == null ? SaveImageResult.failed : await ImageExport.save(png);
        switch (r) {
          case SaveImageResult.saved:
            _say('$what saved to Photos', icon: Icons.photo_library_outlined);
          case SaveImageResult.denied:
            _say('Allow Photos in Settings to save images', error: true);
            await AppInfo.openSettings();
          case SaveImageResult.failed:
            _say("Couldn't save the image", error: true);
        }
      });

  Future<void> copy() => _run((card) async {
        final png = await card.render();
        final ok = png != null && await ImageExport.copy(png);
        _say(ok ? '$what copied' : "Couldn't copy the image", error: !ok, icon: Icons.copy_rounded);
      });

  Future<void> share() => _run((card) async {
        final png = await card.render();
        if (png == null) return _say("Couldn't make the image", error: true);
        await ImageExport.share(png, fileName);
      });
}
