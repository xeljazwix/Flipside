import 'package:flutter/material.dart';

import '../../core/support/platform.dart';
import '../../core/support/links.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import 'about_widgets.dart';

const _points = [
  (
    Icons.cloud_off_rounded,
    'No Flipside server',
    'Flipside has no server of its own and no analytics, ads or crash tracking. '
        'The app talks straight to the services you use.'
  ),
  (
    Icons.person_outline_rounded,
    'Your accounts stay on your phone',
    'YouTube Music and Spotify sign-ins are kept in ${onIPhone ? 'the iPhone\'s Keychain' : 'Android\'s encrypted storage'} '
        'and only sent to Google and Spotify.'
  ),
  (
    Icons.forum_outlined,
    'Sonar uses your own key',
    'Chats go directly to the AI provider you pick, under its privacy terms. '
        'Keys stay in encrypted storage and are left out of backups unless you add them.'
  ),
  (
    Icons.mic_none_rounded,
    'The microphone only when you ask',
    'Song recognition listens only while its screen is open. A short fingerprint, '
        'not the recording, is sent to Shazam.'
  ),
  (
    Icons.receipt_long_outlined,
    'Logs stay on the device',
    'The app log is saved on your phone. It goes out only if you attach it to a '
        'bug report, and sign-in data, keys and email addresses are removed first.'
  ),
  (
    Icons.public_rounded,
    'Lookups',
    'Lyrics, artwork, updates and contributors are fetched from LRCLib, Apple, community lyrics services, '
        'GitHub and similar services. They see an ordinary request, not who you are.'
  ),
];

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    var i = 0;
    return DetailScaffold(
      title: 'Privacy',
      slivers: [
        const SliverToBoxAdapter(child: AboutHeader('PRIVACY')),
        for (final (icon, title, text) in _points)
          SliverToBoxAdapter(
            child: AboutBlock(
              index: i++,
              child: AboutText(icon: icon, title: title, text: text),
            ),
          ),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            child: AboutCard(children: [
              AboutRow(
                leading: const AboutIcon(Icons.open_in_new_rounded),
                title: 'Full privacy note',
                subtitle: 'PRIVACY.md on GitHub',
                onTap: () => openLink(context, Links.privacy),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}
