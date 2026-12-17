import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_sign_in_vocabulary/is_sign_in_vocabulary.dart' show SignIn;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_slack_posting/is_slack_posting.dart' show SlackPostRequests;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart'
    show SlackChannelId, SlackTs, slackPostEndpoint;
import 'package:test/test.dart';

/// The wire contract with Slack's `chat.postMessage`: what is sent, and
/// how each answer is read.
void main() {
  const writer = SlackPostRequests();
  final trajectory = TrajectoryId.startedBy(fixtureEntryId('seed'));
  final inThread = slackPostEndpoint(
    SlackChannelId.parse('C0DEPLOYS')!,
    thread: SlackTs.parse('1800000001.000100'),
  );
  final inDm = slackPostEndpoint(SlackChannelId.parse('D0ADA')!);

  List<PostText> draw(
    String text, {
    String? footer,
    PostsWithPinnedBodyFields? to,
  }) => writer.draw(
    to ?? inThread,
    trajectory,
    PostContent(
      text: PostText.parse(text)!,
      footer: footer == null ? null : PostText.parse(footer),
    ),
  );

  /// The body the flight director sends for [piece] to [to]: Slack's wire.
  JsonObject sent(PostText piece, {PostsWithPinnedBodyFields? to}) =>
      (to ?? inThread).pinned.postBody(piece);

  test('it writes to chat.postMessage on slack.com, and nowhere else', () {
    expect(writer.addresses.map((a) => '${a.origin}${a.path.value}'), [
      'https://slack.com/api/chat.postMessage',
    ]);
    expect(
      '${inThread.origin}${inThread.path.value}',
      'https://slack.com/api/chat.postMessage',
    );
  });

  test('a post is one body: the channel and thread pinned, and the text', () {
    final [r] = draw('staging passed step 1');
    expect(sent(r).asUncheckedMap(), {
      'channel': 'C0DEPLOYS',
      'thread_ts': '1800000001.000100',
      'text': 'staging passed step 1',
    });
  });

  test('a DM names no thread, and nothing but its channel and text', () {
    final [r] = draw('hi', to: inDm);
    expect(sent(r, to: inDm).asUncheckedMap(), {
      'channel': 'D0ADA',
      'text': 'hi',
    });
  });

  test('mentions in the text are shown as written, never pinging', () {
    final [r] = draw('<!channel> & <@U0BEA> a<b>c');
    expect(
      sent(r).string('text'),
      '&lt;!channel&gt; &amp; &lt;@U0BEA&gt; a&lt;b&gt;c',
    );
  });

  test('a long post splits at line breaks, in order, every piece fits', () {
    final line = '${'x' * 99}\n';
    final text = line * 100; // 10,000 code units
    final rs = draw(text);
    expect(rs.length, 3);
    final texts = [for (final r in rs) sent(r).string('text')];
    expect(texts.every((t) => t.length <= SlackPostRequests.piece), isTrue);
    expect(texts.join('\n'), text);
  });

  test('a split never cuts an escape or a character', () {
    final text = '${'y' * 3998}&😀${'z' * 10}';
    final texts = [for (final r in draw(text)) sent(r).string('text')];
    expect(texts.first.endsWith('y'), isTrue);
    expect(texts.join(), '${'y' * 3998}&amp;😀${'z' * 10}');
  });

  test('the footer ends the last message, or follows it when too long', () {
    final [r] = draw('done', footer: 'model: x');
    expect(sent(r).string('text'), 'done\n\nmodel: x');
    final rs = draw('w' * 3999, footer: 'model: x');
    expect(rs.length, 2);
    expect(sent(rs.last).string('text'), 'model: x');
  });

  test('the footer is escaped too, wherever it goes', () {
    final [r] = draw('done', footer: '<!here>');
    expect(sent(r).string('text'), 'done\n\n&lt;!here&gt;');
    final rs = draw('w' * 3999, footer: '<!here>');
    expect(sent(rs.last).string('text'), '&lt;!here&gt;');
  });

  group('Slack\'s answer, read by the rule the grant carries', () {
    // Each status is parsed from a code in its own class's range.
    T status<T extends ResponseStatus>(int code) =>
        ResponseStatus.parse(code)! as T;
    WebResponse answered(String body) =>
        SuccessfulResponse(status(200), body: TextBody(body));
    WebResponse ok(String ts) => answered('{"ok":true,"ts":"$ts"}');
    WebResponse no(String error) => answered('{"ok":false,"error":"$error"}');

    /// What [responses] posted, read through a grant of as many pieces, as
    /// the flight director reads them.
    Outcome<List<PostedMessage>> read(List<WebResponse> responses) =>
        GrantToPostWithPinnedBody.of(
          inThread,
          asSignIn: SignIn.parse('slack-bot')!,
          pieces: [for (final _ in responses) PostText.parse('hi')!],
          readingRule: writer.readingRule,
        )!.outcomeOf([for (final r in responses) Ran(r)]);

    List<String> ids(List<PostedMessage> posted) => [
      for (final p in posted) (p as PostedWithPinnedBodyFields).id.value,
    ];

    test('each ts is a message posted, in order', () {
      final o = read([ok('1800000002.000200'), ok('1800000002.000300')]);
      expect(ids((o as Ran<List<PostedMessage>>).output), [
        '1800000002.000200',
        '1800000002.000300',
      ]);
    });

    test('an error Slack lists as a refusal, or a 429, posted nothing', () {
      for (final r in [
        no('not_in_channel'),
        no('channel_not_found'),
        UnsuccessfulResponse(status(429)),
      ]) {
        expect(read([r]), isA<NothingRan>());
      }
    });

    test('a refusal after a message posted keeps that message', () {
      final o = read([ok('1800000002.000200'), no('is_archived')]);
      expect(ids((o as StoppedPartway<List<PostedMessage>>).done!), [
        '1800000002.000200',
      ]);
    });

    test('anything else may have posted', () {
      for (final r in [
        no('internal_error'),
        no('fatal_error'),
        no('request_timeout'),
        no('an_error_slack_adds_later'),
        answered('{"ok":false}'),
        answered('{"ok":true}'),
        answered('{"ts":"1800000002.000200"}'),
        answered('not json'),
        SuccessfulResponse(status(200)),
        UnsuccessfulResponse(status(500)),
      ]) {
        expect(read([r]), isA<StoppedPartway<List<PostedMessage>>>());
      }
    });

    test('the rule survives the logbook\'s JSON', () {
      expect(
        CreationReadingRule.fromJson(
          JsonValue.decode(jsonEncode(writer.readingRule.toJson())),
        ),
        writer.readingRule,
      );
    });
  });
}
