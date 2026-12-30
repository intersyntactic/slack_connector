import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_slack_posting/is_slack_posting.dart' show drawSlackPost;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

/// The wire contract with Slack's `chat.postMessage`, and with the flight
/// director: every post drawn here is one `OrdinaryPostGrant.of` grants, and
/// what is compared is the message it sends.
void main() {
  final trajectory = TrajectoryId.startedBy(fixtureEntryId('seed'));
  final drawingRequest = fixtureEntryId('allowed post');
  final inThread = slackPostEndpoint(
    SlackChannelId.parse('C0DEPLOYS')!,
    thread: SlackTs.parse('1800000001.000100'),
  );
  final inDm = slackPostEndpoint(SlackChannelId.parse('D0ADA')!);

  PostContent content(String text, {String? footer}) => PostContent(
    text: PostText.parse(text)!,
    footer: footer == null ? null : PostText.parse(footer),
  );

  AnswerToDrawingRequest answer(
    PostContent c, {
    SlackPostShape shape = SlackPostShape.thread,
    PostEndpoint? to,
  }) => drawSlackPost(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    shape: shape.shape,
    to: to ?? inThread,
    content: c,
  );

  /// The messages the flight director sends for what is drawn for [text].
  List<JsonObject> granted(
    String text, {
    String? footer,
    SlackPostShape shape = SlackPostShape.thread,
    PostEndpoint? to,
  }) {
    final c = content(text, footer: footer);
    final grant = OrdinaryPostGrant.of(
      shape: shape.shape,
      to: to ?? inThread,
      asAccount: Account.parse('slack')!,
      trajectory: trajectory,
      drawn: answer(c, shape: shape, to: to) as DrawnPost,
    );
    return [
      for (final request in webSending(grant!).requests)
        switch (request.proposed.body) {
          TextRequestBody(:final text) => JsonObject.decode(text),
          BuiltFile() || null => fail('a post is sent as text'),
        },
    ];
  }

  List<String> texts(List<JsonObject> bodies) => [
    for (final b in bodies) b.string('text'),
  ];

  test('every shape is carried by $slackPostDriver as a chat.postMessage on '
      'slack.com', () {
    for (final s in SlackPostShape.values) {
      expect('${s.shape.driver}', slackPostDriver);
      expect(
        webRequestsOf(s.shape).address.filledIn((_) => 'x')!.path.value,
        '/api/chat.postMessage',
      );
      expect(SlackPostShape.of(s.shape), s);
    }
  });

  test('a thread post: channel and thread pinned, text, no previews', () {
    expect(granted('staging passed step 1'), [
      {
        'channel': 'C0DEPLOYS',
        'thread_ts': '1800000001.000100',
        'text': 'staging passed step 1',
        'unfurl_links': false,
        'unfurl_media': false,
      },
    ]);
  });

  test('a DM post names no thread', () {
    expect(granted('hi', shape: SlackPostShape.directMessage, to: inDm), [
      {
        'channel': 'D0ADA',
        'text': 'hi',
        'unfurl_links': false,
        'unfurl_media': false,
      },
    ]);
  });

  test('the shapes with link previews let Slack unfurl', () {
    expect(granted('x', shape: SlackPostShape.threadWithLinkPreviews), [
      {
        'channel': 'C0DEPLOYS',
        'thread_ts': '1800000001.000100',
        'text': 'x',
        'unfurl_links': true,
        'unfurl_media': true,
      },
    ]);
  });

  test('a shape for other pins, or not Slack\'s, is refused', () {
    final slacks = SlackPostShape.thread.shape;
    final notSlacks = OrdinaryPostShape.of(
      platform: slacks.platform,
      driver: slacks.driver,
      delivery: slacks.delivery,
      body: slacks.body,
      maxRequestsPerPost: 9,
    )!;
    final whatsApp = PostEndpoint.of(PlatformName.parse('whatsapp')!, {
      slackChannelPin: 'C0DEPLOYS',
    })!;
    for (final (shape, to) in [
      (SlackPostShape.directMessage.shape, inThread),
      (SlackPostShape.thread.shape, inDm),
      (SlackPostShape.directMessage.shape, whatsApp),
      (notSlacks, inThread),
    ]) {
      final answer = drawSlackPost(
        trajectory: trajectory,
        drawingRequest: drawingRequest,
        shape: shape,
        to: to,
        content: content('hi'),
      );
      expect((answer as RefusedToDraw).why, const UnknownShape());
    }
  });

  test('mentions in the text are shown as written, never pinging', () {
    expect(texts(granted('<!channel> & <@U0BEA> a<b>c')), [
      '&lt;!channel&gt; &amp; &lt;@U0BEA&gt; a&lt;b&gt;c',
    ]);
  });

  test('a long post splits at line breaks, in order, every piece fits', () {
    final line = '${'x' * 99}\n';
    final text = line * 100; // 10,000 code units
    final ts = texts(granted(text));
    expect(ts.length, 3);
    expect(ts.every((t) => t.length <= slackMaxTextLength), isTrue);
    expect(ts.join('\n'), text);
  });

  test('a split never cuts an escape or a character', () {
    final ts = texts(granted('${'y' * 3998}&😀${'z' * 10}'));
    expect(ts.first.endsWith('y'), isTrue);
    expect(ts.join(), '${'y' * 3998}&amp;😀${'z' * 10}');
  });

  test('a carriage return is sent as a line feed', () {
    expect(texts(granted('a\r\nb\rc')), ['a\nb\nc']);
  });

  test('the footer is a message of its own, escaped', () {
    expect(texts(granted('done', footer: '<!here> model: x')), [
      'done',
      '&lt;!here&gt; model: x',
    ]);
  });

  test('a post over 10 messages is refused, its footer counting', () {
    String lines(int n) => List.filled(n, 'x' * 3999).join('\n');
    expect(texts(granted(lines(10))).length, 10);
    expect(texts(granted(lines(9), footer: 'f')).length, 10);
    for (final (c, messages) in [
      (content(lines(11)), 11),
      (content(lines(10), footer: 'f'), 11),
      (content(lines(140)), 140),
    ]) {
      expect((answer(c) as RefusedToDraw).why, TooManyMessages.of(messages));
    }
  });

  group('Slack\'s answer, read by the shape\'s rule', () {
    // Each status is parsed from a code in its own class's range.
    T status<T extends ResponseStatus>(int code) =>
        ResponseStatus.parse(code)! as T; // cast-ok: code picked per class
    WebResponse answered(String body) =>
        SuccessfulResponse(status(200), body: TextBody(body));
    WebResponse ok(String ts) => answered('{"ok":true,"ts":"$ts"}');
    WebResponse no(String error) => answered('{"ok":false,"error":"$error"}');
    final rule = webRequestsOf(SlackPostShape.thread.shape).response;

    /// What [responses] posted, read as the flight director reads them.
    Outcome<List<PostedMessage>> read(List<WebResponse> responses) {
      final c = content(List.filled(responses.length, 'x' * 3999).join('\n'));
      final grant = OrdinaryPostGrant.of(
        shape: SlackPostShape.thread.shape,
        to: inThread,
        asAccount: Account.parse('slack')!,
        trajectory: trajectory,
        drawn: answer(c) as DrawnPost,
      )!;
      return webSending(grant).outcomeOf([for (final r in responses) Ran(r)]);
    }

    List<String> ids(List<PostedMessage> posted) => [
      for (final p in posted) p.id.value,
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

    test('every shape survives the logbook\'s JSON, rule and all', () {
      for (final s in SlackPostShape.values) {
        final back = PostShape.fromJson(
          JsonValue.decode(jsonEncode(s.shape.toJson())),
        );
        expect(back.id, s.shape.id);
        expect(webRequestsOf(back).response, rule);
      }
    });
  });
}

/// The web requests [grant] is sent as.
PostSentAsWebRequests webSending(GrantToPost grant) => switch (grant.sending) {
  final PostSentAsWebRequests web => web,
  PostBodiesToConversation() => fail('a Slack post is web requests'),
};

/// How [shape] is posted, which for every Slack shape is web requests.
PostAsWebRequests webRequestsOf(PostShape shape) => switch (shape.delivery) {
  final PostAsWebRequests web => web,
  BodiesToPinnedConversation() => fail('a Slack shape posts web requests'),
};
