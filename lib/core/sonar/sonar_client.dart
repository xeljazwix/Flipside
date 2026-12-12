import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'sonar_models.dart';
import 'sonar_sse.dart';
import 'sonar_tools.dart';
import 'sonar_wire.dart';

class SonarException implements Exception {
  final String message;

  final int? status;

  const SonarException(this.message, {this.status});

  @override
  String toString() => message;
}

class SonarCall {
  final Stream<SonarDelta> stream;
  final void Function() cancel;
  const SonarCall(this.stream, this.cancel);
}

class SonarClient {
  SonarClient._();

  static const _connectTimeout = Duration(seconds: 30);

  /// How long an answer may take to start. Thinking models (Gemini's above
  /// all, and on free plans) can think for well over half a minute before
  /// the first word, and the reply only begins then.
  static const _firstReplyTimeout = Duration(seconds: 120);

  /// Tool rounds in one answer before the model is asked to answer with
  /// what it has. Every round is a request, and free plans allow only a
  /// few a minute, so an answer uses at most this many plus one.
  static const maxToolRounds = 3;

  /// Rounds in which lookups run. Later rounds only show what was found
  /// (cards, pictures, a draft, a question), so a model that keeps
  /// searching still gets to show its picks.
  static const lookupRounds = 2;

  /// The longest rate-limit wait sat out before giving up, and how many
  /// waits one answer may take.
  static const maxRateWait = Duration(seconds: 45);
  static const maxRateWaits = 2;

  /// Starts a streaming answer. Errors arrive as a [SonarException] on the
  /// stream.
  ///
  /// With [tools], the model may call them: each call arrives as a
  /// [SonarToolRequest] that the listener completes with the result, and
  /// the answer goes on in a new round. [system] gets whether the tools are
  /// offered (a model that rejects them answers without).
  static SonarCall chat({
    required SonarProvider provider,
    required String key,
    required String model,
    required String Function(bool tools) system,
    required List<SonarTurn> turns,
    required ThinkingLevel thinking,
    required bool canThink,
    List<SonarToolSpec> tools = const [],
  }) {
    http.Client? client;
    var cancelled = false;
    var useTools = tools.isNotEmpty;
    var rateWaits = 0;
    late final StreamController<SonarDelta> out;

    // One round's response. The optional parameters are the usual reason
    // for a 400, and a model without tool support answers 400 or 404: the
    // plainer request may still work.
    Future<http.StreamedResponse?> open(int round, List<Map<String, Object?>> extra) async {
      final attempts = [
        (extras: true, tools: useTools),
        (extras: false, tools: useTools),
        if (useTools && round == 0) (extras: false, tools: false),
      ];
      for (var i = 0; i < attempts.length; i++) {
        final a = attempts[i];
        if (cancelled) return null;
        final req = SonarWire.chat(
          provider: provider,
          key: key,
          model: model,
          system: system(a.tools),
          turns: turns,
          thinking: thinking,
          canThink: canThink,
          extras: a.extras,
          tools: a.tools ? tools : const [],
          extra: extra,
        );
        client = http.Client();
        final http.StreamedResponse res;
        try {
          res = await client!.send(_request(req)).timeout(_firstReplyTimeout);
        } on TimeoutException {
          client?.close();
          throw SonarException('${provider.label} took more than two minutes to start '
              'answering. Try again, or switch to Fast.');
        } on SocketException {
          throw SonarException("Couldn't reach ${provider.label}. Check your connection.");
        } on http.ClientException {
          if (cancelled) return null;
          throw SonarException("Couldn't reach ${provider.label}. Check your connection.");
        }
        if (res.statusCode == 200) {
          if (useTools && !a.tools) {
            useTools = false;
            out.add(const SonarNotice(
                "This model can't use Flipside's search, so it answered from memory."));
          }
          return res;
        }
        final body = await res.stream.bytesToString().catchError((_) => '');
        client?.close();
        // A free plan's per-minute limit: wait it out (once or twice, when
        // the provider says how long) instead of failing the answer.
        if (res.statusCode == 429 && rateWaits < maxRateWaits) {
          final wait = SonarWire.retryAfter(res.headers, body);
          if (wait != null && wait <= maxRateWait) {
            rateWaits++;
            final secs = (wait.inMilliseconds / 1000).ceil();
            out.add(SonarNotice('Waited ${secs}s for ${provider.label}\'s rate limit.'));
            await Future<void>.delayed(wait + const Duration(milliseconds: 500));
            i--;
            continue;
          }
        }
        final retry = i < attempts.length - 1 &&
            (res.statusCode == 400 || (res.statusCode == 404 && a.tools && round == 0));
        if (!retry) {
          throw SonarException(SonarWire.httpError(provider, res.statusCode, body),
              status: res.statusCode);
        }
      }
      return null;
    }

    Future<void> run() async {
      final extra = <Map<String, Object?>>[];
      for (var round = 0;; round++) {
        final res = await open(round, extra);
        if (res == null || cancelled) return;
        // OpenAI streams no reasoning text: say it is thinking until the
        // answer starts.
        if (provider == SonarProvider.openai && canThink && thinking != ThinkingLevel.off) {
          out.add(const SonarThinkingStarted());
        }
        final parser = SonarStreamParser(provider, round: round);
        try {
          await for (final e in decodeSse(res.stream)) {
            if (cancelled) return;
            for (final d in parser.add(e)) {
              if (d is SonarStreamError) throw SonarException(d.message);
              out.add(d);
            }
            if (parser.done) break;
          }
        } on http.ClientException {
          if (cancelled) return;
          throw SonarException('The connection to ${provider.label} dropped.');
        } on SocketException {
          if (cancelled) return;
          throw SonarException('The connection to ${provider.label} dropped.');
        }
        for (final d in parser.close()) {
          out.add(d);
        }
        client?.close();

        final calls = useTools ? parser.toolCalls : const <SonarToolCall>[];
        if (calls.isEmpty || cancelled) return;
        extra.add(parser.assistantMessage());
        final results = <String>[];
        for (final c in calls) {
          if (round >= lookupRounds && !SonarTools.display.contains(c.name)) {
            results.add(SonarTools.noMoreLookups);
            continue;
          }
          final req = SonarToolRequest(c);
          out.add(req);
          String r;
          try {
            r = await req.result.future.timeout(const Duration(seconds: 45));
          } on TimeoutException {
            r = '{"error": "The tool took too long."}';
          }
          if (cancelled) return;
          results.add(r);
        }
        // Cards or a draft shown without trouble end the answer: the model
        // wrote its words before calling them, and asking it again would
        // cost another request.
        if (round >= maxToolRounds || SonarTools.endsAnswer(calls, results)) return;
        extra.addAll(SonarWire.toolResults(provider, calls, results));
      }
    }

    void stop() {
      cancelled = true;
      client?.close();
    }

    out = StreamController<SonarDelta>(
      onListen: () async {
        try {
          await run();
        } on SonarException catch (e) {
          if (!cancelled) out.addError(e);
        } catch (e) {
          if (!cancelled) out.addError(SonarException('Something went wrong: $e'));
        } finally {
          client?.close();
          await out.close();
        }
      },
      onCancel: stop,
    );
    return SonarCall(out.stream, stop);
  }

  static Future<List<SonarModel>> models(SonarProvider p, String key) async {
    final req = SonarWire.models(p, key);
    final client = http.Client();
    try {
      final res = await client.send(_request(req)).timeout(_connectTimeout);
      final body = await res.stream.bytesToString();
      if (res.statusCode != 200) {
        throw SonarException(SonarWire.httpError(p, res.statusCode, body), status: res.statusCode);
      }
      final Object? json;
      try {
        json = jsonDecode(body);
      } catch (_) {
        throw SonarException('${p.label} sent a model list Flipside could not read.');
      }
      return SonarWire.parseModels(p, json);
    } on TimeoutException {
      throw SonarException('${p.label} took too long to answer.');
    } on SocketException {
      throw SonarException("Couldn't reach ${p.label}. Check your connection.");
    } on http.ClientException {
      throw SonarException("Couldn't reach ${p.label}. Check your connection.");
    } finally {
      client.close();
    }
  }

  static http.Request _request(SonarRequest r) {
    final req = http.Request(r.method, r.uri)..headers.addAll(r.headers);
    final body = r.body;
    if (body != null) req.body = jsonEncode(body);
    return req;
  }
}
