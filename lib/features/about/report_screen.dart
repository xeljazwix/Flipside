import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/support/platform.dart';
import '../../core/debug/app_log.dart';
import '../../core/support/app_info.dart';
import '../../core/support/issue_report.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/social_logo.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import '../../core/ui/widgets/neu_switch.dart';
import '../../core/ui/widgets/neu_text_field.dart';

/// Bug report or feedback, written in the app and posted as a prefilled
/// GitHub issue in the browser.
class ReportScreen extends ConsumerStatefulWidget {
  final ReportKind kind;
  const ReportScreen({super.key, this.kind = ReportKind.bug});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  late ReportKind _kind = widget.kind;
  final _title = TextEditingController();
  final _comment = TextEditingController();
  final _steps = TextEditingController();
  bool _withDevice = true;
  bool _withLog = true;

  bool get _bug => _kind == ReportKind.bug;

  @override
  void dispose() {
    _title.dispose();
    _comment.dispose();
    _steps.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_comment.text.trim().isEmpty) {
      showToast(context, _bug ? 'Describe what happened first' : 'Write your feedback first',
          error: true);
      return;
    }
    final info = await ref.read(appInfoProvider.future);
    final log = _bug && _withLog ? AppLog.full : '';
    final uri = IssueReport.build(
      kind: _kind,
      title: _title.text,
      comment: _comment.text,
      steps: _steps.text,
      device: _withDevice ? info.describe() : '',
      log: log,
    );
    if (log.isNotEmpty) await Clipboard.setData(ClipboardData(text: log));
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!ok) {
      showToast(context, "Couldn't open GitHub", error: true);
    } else if (log.isNotEmpty) {
      showToast(context, 'The full log is on your clipboard', icon: Icons.content_paste_rounded);
    }
  }

  void _showLog() {
    final log = AppLog.full;
    showNeuSheet<void>((c) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('APP LOG', style: NeuTheme.label(c)),
              const SizedBox(height: 6),
              Text('Sign-in data, keys and email addresses are already removed.',
                  style: NeuTheme.caption(c, size: 12.5)),
              const SizedBox(height: 14),
              Flexible(
                child: Container(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.55),
                  padding: const EdgeInsets.all(14),
                  decoration: NeuTheme.insetDecoration(NeuTheme.surface(c), radius: 18),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: SelectableText(log, style: NeuTheme.caption(c, size: 11)),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              NeuButton(
                expanded: true,
                borderRadius: 22,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: log));
                  if (c.mounted) showToast(c, 'Log copied', icon: Icons.content_copy_rounded);
                },
                child: const Text('Copy log'),
              ),
            ],
          ),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    var i = 0;

    Widget field(String label, Widget child) => FadeSlideIn(
          index: i++,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 6, bottom: 10),
                  child: Text(label, style: NeuTheme.label(context)),
                ),
                child,
              ],
            ),
          ),
        );

    return DetailScaffold(
      title: _bug ? 'Report a bug' : 'Send feedback',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top + 70, 20, 18),
            child: AnimatedSwitcher(
              duration: NeuTheme.animDuration,
              child: Text(
                _bug ? 'REPORT A BUG' : 'SEND FEEDBACK',
                key: ValueKey(_kind),
                style: NeuTheme.display(context, size: 26),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: NeuTabs(
              labels: const ['Bug', 'Feedback'],
              index: _bug ? 0 : 1,
              onChanged: (n) {
                HapticFeedback.selectionClick();
                setState(() => _kind = n == 0 ? ReportKind.bug : ReportKind.feedback);
              },
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: field(
            'TITLE',
            NeuTextField(
              controller: _title,
              hintText: _bug ? 'Short summary of the problem' : 'Short summary of your idea',
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: field(
            _bug ? 'WHAT HAPPENED?' : 'YOUR FEEDBACK',
            NeuTextField(
              controller: _comment,
              hintText: _bug
                  ? 'What went wrong, and what did you expect instead?'
                  : 'What would you like to see or change, and why?',
              minLines: 5,
              maxLines: 10,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AnimatedSize(
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            child: _bug
                ? field(
                    'STEPS TO REPRODUCE',
                    NeuTextField(
                      controller: _steps,
                      hintText: '1. Play an album\n2. Lock the phone\n3. ...',
                      minLines: 3,
                      maxLines: 8,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ),
        SliverToBoxAdapter(
          child: field(
            'ATTACH',
            NeuContainer(
              borderRadius: 26,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  _SwitchRow(
                    icon: Icons.phone_android_rounded,
                    title: 'Device info',
                    subtitle: 'App version, phone model, ${onIPhone ? 'iOS' : 'Android'} version',
                    value: _withDevice,
                    onChanged: (v) => setState(() => _withDevice = v),
                  ),
                  if (_bug) ...[
                    _SwitchRow(
                      icon: Icons.receipt_long_rounded,
                      title: 'App log',
                      subtitle: 'Recent activity and errors, without sign-in data or keys',
                      value: _withLog,
                      onChanged: (v) => setState(() => _withLog = v),
                    ),
                    InkWell(
                      onTap: _showLog,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        child: Row(
                          children: [
                            Icon(Icons.visibility_outlined,
                                color: NeuTheme.onSurfaceVariant(context)),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text('See the log',
                                  style: NeuTheme.body(context,
                                      size: 15, weight: FontWeight.w600)),
                            ),
                            Icon(Icons.chevron_right_rounded,
                                color: NeuTheme.onSurfaceVariant(context)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: FadeSlideIn(
            index: i++,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(
                children: [
                  NeuButton.accent(
                    expanded: true,
                    height: 54,
                    borderRadius: 27,
                    onPressed: _send,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SocialLogo(
                            social: Social.github,
                            size: 20,
                            color: NeuTheme.onAccentColor(context),
                          ),
                          const SizedBox(width: 10),
                          const Text('Open on GitHub'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Your report opens in the browser as a GitHub issue, ready to '
                    'check and post. You need a free GitHub account to post it.',
                    textAlign: TextAlign.center,
                    style: NeuTheme.caption(context, size: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: keyboard)),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: NeuTheme.onSurfaceVariant(context)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                  Text(subtitle, style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            NeuSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
