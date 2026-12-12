import 'links.dart';

enum ReportKind { bug, feedback }

/// Builds the link that opens a prefilled GitHub issue form.
///
/// The query parameters fill the form fields by their ids in
/// `.github/ISSUE_TEMPLATE/bug_report.yml` and `feedback.yml`. Browsers and
/// GitHub refuse very long links, so the log is cut from its start (oldest
/// lines first) to keep the whole link under [maxLength]; the full log is
/// copied to the clipboard separately.
class IssueReport {
  static const maxLength = 7000;
  static const _cutNote = '[earlier lines cut, the full log is on the clipboard]';

  static Uri build({
    required ReportKind kind,
    required String title,
    required String comment,
    String steps = '',
    String device = '',
    String log = '',
  }) {
    final bug = kind == ReportKind.bug;
    final fields = <String, String>{
      'template': bug ? 'bug_report.yml' : 'feedback.yml',
      'title': title.trim().isEmpty ? (bug ? '[Bug] ' : '[Feedback] ') : title.trim(),
      bug ? 'description' : 'feedback': comment.trim(),
      if (bug && steps.trim().isNotEmpty) 'steps': steps.trim(),
      if (device.isNotEmpty) 'device': device,
    };
    final base = Uri.https('github.com', '/${Links.repo}/issues/new', fields);
    if (!bug || log.trim().isEmpty) return base;

    var lines = log.trimRight().split('\n');
    var cut = false;
    while (lines.isNotEmpty) {
      final text = cut ? '$_cutNote\n${lines.join('\n')}' : lines.join('\n');
      final uri = Uri.https('github.com', '/${Links.repo}/issues/new', {...fields, 'logs': text});
      if (uri.toString().length <= maxLength) return uri;
      cut = true;
      // Drop a tenth at a time so very long logs do not take a pass per line.
      lines = lines.sublist((lines.length / 10).ceil().clamp(1, lines.length));
    }
    return base;
  }
}
