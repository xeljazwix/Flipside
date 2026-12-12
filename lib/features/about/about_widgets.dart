import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/toast.dart';
import '../../core/ui/widgets/neu_container.dart';

Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showToast(context, "Couldn't open the link", error: true);
}

/// The page title used by the About pages, under the floating top bar.
class AboutHeader extends StatelessWidget {
  final String title;
  const AboutHeader(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 70, 20, 22),
      child: Text(title, style: NeuTheme.display(context, size: 26)),
    );
  }
}

/// A labelled group on the About pages.
class AboutBlock extends StatelessWidget {
  final String? label;
  final Widget child;
  final int index;
  const AboutBlock({super.key, this.label, required this.child, this.index = 0});

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      index: index,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 12),
                child: Text(label!, style: NeuTheme.label(context)),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// A raised card holding rows.
class AboutCard extends StatelessWidget {
  final List<Widget> children;
  const AboutCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      borderRadius: 26,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(children: children),
    );
  }
}

class AboutRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  const AboutRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            SizedBox.square(dimension: 24, child: Center(child: leading)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                  if (subtitle != null)
                    Text(subtitle!, style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: NeuTheme.onSurfaceVariant(context)),
          ],
        ),
      ),
    );
  }
}

/// A row icon in the idle color.
class AboutIcon extends StatelessWidget {
  final IconData icon;
  const AboutIcon(this.icon, {super.key});

  @override
  Widget build(BuildContext context) =>
      Icon(icon, color: NeuTheme.onSurfaceVariant(context));
}

/// A paragraph card for plain text (privacy, credits notes).
class AboutText extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const AboutText({super.key, required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      borderRadius: 26,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 20),
            child: Icon(icon, size: 20, color: NeuTheme.accentColor(context)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: NeuTheme.body(context, size: 15, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(text, style: NeuTheme.caption(context, size: 13).copyWith(height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
