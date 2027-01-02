import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_flight_director_entries/is_flight_director_entries.dart'
    show DrawingRequest;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show BuiltFile, TextRequestBody;
import 'package:test/test.dart';

/// slack-post-drawing against the logbook service itself: that Slack's
/// platform and drawing are the ones it runs, under the kinds and exit codes
/// its service is set up for. is_post_drawing_loop tests the loop.
void main() {
  final me = Process.runSync('id', ['-un']).stdout.toString().trim();
  const request = 'drawing-request.slack';
  const answer = 'answer-to-drawing-request.slack';
  // One user is the flight director and the drawing program here.
  const extendsLines = 'extends: $request -\nextends: $answer $request\n';

  late Directory dir;
  // Unix socket paths are short, about 104 bytes on macOS.
  setUp(() => dir = Directory('/tmp').createTempSync('sd'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Starts the logbook service with [senders], and gives what stops it.
  Future<Future<void> Function()> serve(String senders) async {
    final folder = Directory('${dir.path}/logbook')..createSync();
    File('${dir.path}/senders').writeAsStringSync(senders);
    final process = await Process.start(
      Platform.resolvedExecutable,
      ['run', 'is_logbook_service:service'],
      environment: {
        'LOGBOOK_DIR': folder.path,
        'LOGBOOK_SOCKET': '${dir.path}/w.sock',
        'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
        'LOGBOOK_SENDERS': '${dir.path}/senders',
      },
    );
    Future<void> stop() async {
      process.kill();
      await process.exitCode;
    }

    addTearDown(stop);
    final said = StringBuffer();
    process.stderr.transform(utf8.decoder).listen(said.write);
    final listening = Completer<void>();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line.startsWith('code ') && !listening.isCompleted) {
              listening.complete();
            }
          },
          onDone: () {
            if (!listening.isCompleted) {
              listening.completeError(StateError('no logbook: $said'));
            }
          },
        );
    await listening.future.timeout(const Duration(seconds: 60));
    return stop;
  }

  /// Runs the program as its service does, and gives its exit code. Each line
  /// it says goes to [logged].
  Future<int> draws(
    List<String> logged, {
    List<String> args = const [],
    String? sockets,
  }) async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      ['bin/slack_post_drawing.dart', ...args],
      environment: {
        'LOGBOOK_READ_SOCKET': sockets ?? '${dir.path}/r.sock',
        'LOGBOOK_WRITE_SOCKET': sockets ?? '${dir.path}/w.sock',
      },
    );
    addTearDown(process.kill);
    await process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach(logged.add);
    return process.exitCode;
  }

  final asked = DrawingRequest.of(
    proposal: fixtureEntryId('proposal'),
    trajectory: TrajectoryId.startedBy(fixtureEntryId('seed')),
    shape: SlackPostShape.thread.shape,
    to: slackPostEndpoint(
      SlackChannelId.parse('C0DEPLOYS')!,
      thread: SlackTs.parse('1800000001.000100'),
    ),
    content: PostContent(
      text: PostText.parse('hello <!here>')!,
      footer: PostText.parse('a footer'),
    ),
  )!;

  Future<void> ask() async {
    final result = await LogbookWriter('${dir.path}/w.sock')
        .write(asked.kind, asked.toEntryBody());
    expect(result, isA<Written>());
  }

  test('answers a request with what the flight director grants and sends, and '
      'gives 1 when the logbook goes away', () async {
    final stop = await serve(
      '$me $request $answer\n${extendsLines}reads: $me *\n',
    );
    await ask();
    final logged = <String>[];
    final code = draws(logged);
    final answers = LogbookReader('${dir.path}/r.sock')
        .subscribe(kinds: {DrawingRequest.answerKindFor(slackPlatform)});
    final entry = await answers
        .where((item) => item is Entry)
        .cast<Entry>()
        .first
        .timeout(const Duration(seconds: 20));
    final drawn = switch (AnswerToDrawingRequest.fromJson(
      JsonValue.decode(utf8.decode(entry.body)),
    )) {
      final DrawnPost drawn => drawn,
      RefusedToDraw(:final why) => fail('$why'),
    };
    final grant = OrdinaryPostGrant.of(
      shape: asked.shape,
      to: asked.to,
      asAccount: Account.parse('slack')!,
      trajectory: asked.trajectory,
      drawn: drawn,
    )!;
    expect(
      [
        for (final request in (switch (grant.sending) {
          final PostSentAsWebRequests web => web,
          PostBodiesToConversation() => fail('a Slack post is web requests'),
        }).requests)
          JsonObject.decode(switch (request.proposed.body) {
            TextRequestBody(:final text) => text,
            BuiltFile() || null => fail('a post is sent as text'),
          }),
      ],
      [
        for (final text in ['hello &lt;!here&gt;', 'a footer'])
          {
            'channel': 'C0DEPLOYS',
            'thread_ts': '1800000001.000100',
            'text': text,
            'unfurl_links': false,
            'unfurl_media': false,
          },
      ],
    );
    await stop();
    expect(await code.timeout(const Duration(seconds: 20)), 1);
    // A deploy waits for this line.
    expect(logged, contains(startsWith('slack-post-drawing: caught up: ')));
    expect(logged.join('\n'), isNot(contains('hello')));
  });

  test('gives 78 when the sender table lets it write no answer', () async {
    await serve('$me $request\n${extendsLines}reads: $me *\n');
    await ask();
    final logged = <String>[];
    expect(await draws(logged).timeout(const Duration(seconds: 20)), 78);
    expect(logged.join('\n'), contains(answer));
  });

  test('gives 64 for an argument, 78 without the sockets set, and 1 with no '
      'logbook there', () async {
    for (final (args, sockets, code) in [
      (const ['answer-requests'], null, 64),
      (const <String>[], '', 78),
      (const <String>[], 'relative.sock', 78),
      (const <String>[], null, 1),
    ]) {
      final logged = <String>[];
      expect(await draws(logged, args: args, sockets: sockets), code);
      expect(logged, isNotEmpty, reason: 'flushed before it exits');
    }
  });
}
