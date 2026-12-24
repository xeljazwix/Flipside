import 'package:flutter/material.dart';

import '../../core/support/links.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import 'about_widgets.dart';

class _Credit {
  final String name;
  final String what;
  final String license;
  final String url;
  const _Credit(this.name, this.what, this.license, this.url);
}

const _code = [
  _Credit('shazamio-core', 'Song recognition fingerprinting, ported to Dart. '
      'Copyright (c) 2024 dotX12.', 'MIT', 'https://github.com/shazamio/shazamio-core'),
  _Credit('Simple Icons', 'Discord, X and GitHub marks.', 'CC0 1.0', 'https://simpleicons.org'),
  _Credit('Inter', 'The app\'s text font, by Rasmus Andersson.', 'SIL OFL 1.1',
      'https://rsms.me/inter/'),
  _Credit('Akira Expanded', 'The display font, by Typologic (demo version).', 'Demo license',
      'https://www.dafont.com/akira-expanded.font'),
];

const _packages = [
  _Credit('Flutter', 'The UI toolkit.', 'BSD-3-Clause', 'https://flutter.dev'),
  _Credit('just_audio', 'Playback through ExoPlayer and AVPlayer.', 'MIT', 'https://pub.dev/packages/just_audio'),
  _Credit('audio_service', 'Media notification and lock screen controls.', 'MIT',
      'https://pub.dev/packages/audio_service'),
  _Credit('youtube_explode_dart', 'A fallback for audio streams.', 'BSD-3-Clause',
      'https://pub.dev/packages/youtube_explode_dart'),
  _Credit('Riverpod', 'App state.', 'MIT', 'https://riverpod.dev'),
  _Credit('go_router', 'Navigation.', 'BSD-3-Clause', 'https://pub.dev/packages/go_router'),
  _Credit('liquid_glass_widgets', 'The optional liquid glass look.', 'MIT',
      'https://pub.dev/packages/liquid_glass_widgets'),
  _Credit('Dio and http', 'Networking.', 'MIT / BSD-3-Clause', 'https://pub.dev/packages/dio'),
  _Credit('palette_generator', 'Accent colors from artwork.', 'BSD-3-Clause',
      'https://pub.dev/packages/palette_generator'),
  _Credit('record', 'Microphone input for song recognition.', 'BSD-3-Clause',
      'https://pub.dev/packages/record'),
];

const _services = [
  _Credit('YouTube Music', 'Music, search, library and audio, through its web API.', 'Unofficial',
      'https://music.youtube.com'),
  _Credit('Spotify', 'Optional library and Canvas videos.', 'Unofficial', 'https://spotify.com'),
  _Credit('JioSaavn', 'Optional 320 kbps audio.', 'Unofficial', 'https://www.jiosaavn.com'),
  _Credit('LRCLib', 'Synced lyrics.', 'Free API', 'https://lrclib.net'),
  _Credit('LyricsPlus', 'Word-by-word lyrics.', 'Community API', 'https://lyricsplus.binimum.org'),
  _Credit('lrc.red', 'Word-by-word lyrics.', 'Community API', 'https://lrc.red'),
  _Credit('Unison', 'Word-by-word lyrics.', 'Community API', 'https://unison.boidu.dev'),
  _Credit('LRCMux', 'Word-by-word lyrics.', 'Community API', 'https://api.lrcmux.dev'),
  _Credit('Apple Music and iTunes Search', 'Motion artwork and word-by-word lyrics.', 'Public API',
      'https://www.apple.com/apple-music/'),
  _Credit('Shazam', 'Song recognition.', 'Unofficial', 'https://www.shazam.com'),
  _Credit('Wikipedia, Deezer and Google News', 'Free lookups for Sonar.', 'Public API',
      'https://www.wikipedia.org'),
];

/// Credits and licenses: the code Flipside includes, the packages it is
/// built with and the services it talks to.
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    var i = 0;
    Widget group(String label, List<_Credit> list) => AboutBlock(
          index: i++,
          label: label,
          child: AboutCard(children: [
            for (final c in list)
              AboutRow(
                leading: const AboutIcon(Icons.code_rounded),
                title: c.name,
                subtitle: '${c.what}  ·  ${c.license}',
                onTap: () => openLink(context, c.url),
              ),
          ]),
        );

    return DetailScaffold(
      title: 'Credits',
      slivers: [
        const SliverToBoxAdapter(child: AboutHeader('CREDITS')),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            child: const AboutText(
              icon: Icons.favorite_rounded,
              title: 'Made possible by open source',
              text: 'Flipside is released under the MIT License. It builds on the '
                  'work below; thank you to everyone behind it.',
            ),
          ),
        ),
        SliverToBoxAdapter(child: group('INCLUDED IN FLIPSIDE', _code)),
        SliverToBoxAdapter(child: group('BUILT WITH', _packages)),
        SliverToBoxAdapter(child: group('SERVICES', _services)),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            label: 'EVERYTHING ELSE',
            child: AboutCard(children: [
              AboutRow(
                leading: const AboutIcon(Icons.description_outlined),
                title: 'All package licenses',
                subtitle: 'The full license text of every package in the app',
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Flipside',
                  applicationLegalese: 'MIT License, (c) ${Links.developerName}',
                ),
              ),
              AboutRow(
                leading: const AboutIcon(Icons.gavel_rounded),
                title: 'Flipside license',
                subtitle: 'MIT License',
                onTap: () => openLink(context, '${Links.repoUrl}/blob/main/LICENSE'),
              ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
            child: Text(
              'Flipside is not affiliated with, endorsed by or connected to any of '
              'the services above. All trademarks belong to their owners.',
              textAlign: TextAlign.center,
              style: NeuTheme.caption(context, size: 12),
            ),
          ),
        ),
      ],
    );
  }
}
