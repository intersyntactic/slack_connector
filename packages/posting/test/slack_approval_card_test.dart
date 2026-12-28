import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_slack_posting/is_slack_posting.dart' show drawSlackPost;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show BuiltFile, TextRequestBody;
import 'package:test/test.dart';

/// The wire contract of an approval card: what Slack is sent, and that the
/// flight director's check grants the card drawn here and nothing near it.
void main() {
  final trajectory = TrajectoryId.startedBy(fixtureEntryId('seed'));
  final drawingRequest = fixtureEntryId('allowed card');
  final inThread = slackPostEndpoint(
    SlackChannelId.parse('C0DEPLOYS')!,
    thread: SlackTs.parse('1800000001.000100'),
  );
  final inDm = slackPostEndpoint(SlackChannelId.parse('D0ADA')!);
  final secrets = ApprovalCardSecrets.of(
    approve: ApprovalCardSecret.parse('a1' * 32)!,
    refuse: ApprovalCardSecret.parse('b2' * 32)!,
  )!;

  ApprovalCardContent card({
    String why = 'Ada asked for it',
    String whatItDoes = 'Posts one message to the customer',
    String change = '{"to": "+61400000001"}',
  }) => ApprovalCardContent.showing(
    why: PostText.parse(why)!,
    whatItDoes: PostText.parse(whatItDoes)!,
    change: PostText.parse(change)!,
  );

  AnswerToDrawingRequest answer(
    ApprovedText content, {
    PostShape? shape,
    PostEndpoint? to,
  }) => drawSlackPost(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    shape: shape ?? SlackApprovalCardShape.thread.shape,
    to: to ?? inThread,
    content: content,
  );

  JsonObject drawn(
    ApprovedText content, {
    PostShape? shape,
    PostEndpoint? to,
  }) => switch (answer(content, shape: shape, to: to)) {
    DrawnPost(:final bodies) => bodies.single,
    RefusedToDraw(:final why) => fail('refused: $why'),
  };

  GrantToPost? granted(
    ApprovalCardContent content,
    JsonObject body, {
    SlackApprovalCardShape shape = SlackApprovalCardShape.thread,
    PostEndpoint? to,
  }) => GrantToPost.of(
    shape: shape.shape,
    to: to ?? inThread,
    asAccount: Account.parse('slack')!,
    trajectory: trajectory,
    content: content,
    cardSecrets: secrets,
    drawn: DrawnPost.of(
      trajectory: trajectory,
      drawingRequest: drawingRequest,
      bodies: [body],
    )!,
  );

  /// The one request body [grant] sends, as Slack reads it.
  Object? sent(GrantToPost grant) => switch (grant.sending) {
    PostSentAsWebRequests(:final requests) =>
      switch (requests.single.proposed.body) {
        TextRequestBody(:final text) => jsonDecode(text),
        BuiltFile() || null => fail('a card is sent as text'),
      },
    PostBodiesToConversation() => fail('a Slack card is a web request'),
  };

  Map<String, Object?> heading(String text) => {
    'type': 'header',
    'text': {'type': 'plain_text', 'text': text, 'emoji': false},
  };
  Map<String, Object?> section(String text) => {
    'type': 'section',
    'text': {'type': 'plain_text', 'text': text, 'emoji': false},
    'expand': true,
  };
  Map<String, Object?> quote(String text) => {
    'type': 'rich_text',
    'elements': [
      {
        'type': 'rich_text_quote',
        'elements': [
          {'type': 'text', 'text': text},
        ],
      },
    ],
  };
  Map<String, Object?> button(String id, String label, String value) => {
    'type': 'button',
    'action_id': id,
    'text': {'type': 'plain_text', 'text': label, 'emoji': false},
    'value': value,
  };

  test('a card in a thread, as Slack is sent it', () {
    final c = card(why: 'ok', whatItDoes: 'posts', change: 'x');
    expect(sent(granted(c, drawn(c))!), {
      'channel': 'C0DEPLOYS',
      'thread_ts': '1800000001.000100',
      'text': 'An approval is waiting for you',
      'unfurl_links': false,
      'unfurl_media': false,
      'blocks': [
        heading('What this does'),
        section('posts'),
        heading('Exactly what will be done'),
        section('x'),
        heading("The agent's reason, in its own words"),
        quote('ok'),
        {
          'type': 'actions',
          'block_id': '1800000001.000100',
          'elements': [
            button('approval_card_approve', 'Approve', 'a1' * 32),
            button('approval_card_refuse', 'Refuse', 'b2' * 32),
          ],
        },
      ],
    });
  });

  test('a card in a DM names no thread', () {
    const shape = SlackApprovalCardShape.directMessage;
    final body = drawn(card(), shape: shape.shape, to: inDm);
    expect(body.has('thread_ts'), isFalse);
    expect(
      body.objects('blocks').last.string('block_id'),
      slackCardBlockIdInDm,
    );
    expect(granted(card(), body, shape: shape, to: inDm), isNotNull);
  });

  test('the drawing holds no secret', () {
    final text = jsonEncode(drawn(card()));
    expect(text, isNot(contains('a1' * 32)));
    expect(text, isNot(contains('b2' * 32)));
  });

  /// The account, the action and the reason, as [body] holds them.
  ({String account, String action, String reason}) texts(JsonObject body) {
    final blocks = body.objects('blocks');
    String sectionText(int i) => blocks[i].object('text').string('text');
    return (
      account: sectionText(1),
      action: sectionText(3),
      reason: blocks[5]
          .objects('elements')
          .single
          .objects('elements')
          .single
          .string('text'),
    );
  }

  final ascii = [for (var c = 0x20; c < 0x7f; c++) String.fromCharCode(c)];
  final lettersAndDigits = RegExp('[A-Za-z0-9]');

  test('every ASCII character but a letter or digit is kept from the next', () {
    final c = card(
      whatItDoes: 'a${ascii.join()}',
      change: 'a${ascii.join()}',
      why: 'a${ascii.join()}',
    );
    expect(granted(c, drawn(c)), isNotNull);
    final shown = texts(drawn(c));
    final exact = [
      'a',
      for (final c in ascii) lettersAndDigits.hasMatch(c) ? c : '$c\u200b',
    ].join();
    expect(shown.account, exact);
    expect(shown.action, exact);
    expect(
      shown.reason,
      [
        'a',
        for (final c in ascii)
          c == ' ' || lettersAndDigits.hasMatch(c) ? c : '$c\u200b',
      ].join(),
    );
  });

  test('words written right to left keep their order in the action', () {
    for (final (written, shown) in [
      ('xא ב', 'xא\u200e \u200bב\u200e'),
      ('xא😀ב', 'xא\u200e😀ב\u200e'),
      ('xא10', 'xא\u200e10'),
      ('xع٣ع', 'xع\u200e٣\u200eع\u200e'),
    ]) {
      final c = card(change: written);
      expect(texts(drawn(c)).action, shown);
      expect(granted(c, drawn(c)), isNotNull);
    }
  });

  test(
    'the action marks its line ends, and each line starts left to right',
    () {
      final c = card(change: 'a  b\nא↵d');
      expect(
        texts(drawn(c)).action,
        'a \u200b \u200bb↵\n\u200eא\u200e⟨U+21B5⟩d',
      );
      expect(granted(c, drawn(c)), isNotNull);
    },
  );

  test('a text that passes its limit once escaped is refused as too long', () {
    for (final (ok, c) in [
      (true, card(change: 'x' * slackCardMaxLengths.change)),
      (false, card(change: 'x' * (slackCardMaxLengths.change + 1))),
      (true, card(change: '&' * (slackCardMaxLengths.change ~/ 2))),
      (false, card(change: '&' * (slackCardMaxLengths.change ~/ 2 + 1))),
      (false, card(whatItDoes: 'x' * (slackCardMaxLengths.whatItDoes + 1))),
      (false, card(why: 'x' * (slackCardMaxLengths.why + 1))),
    ]) {
      switch (answer(c)) {
        case DrawnPost(:final bodies):
          expect(ok, isTrue);
          expect(granted(c, bodies.single), isNotNull);
        case RefusedToDraw(:final why):
          expect(ok, isFalse);
          expect(why, WhyNotDrawn.tooLong);
      }
    }
  });

  test('a card under a post shape, or a post under a card\'s, is refused', () {
    for (final a in [
      answer(card(), shape: SlackPostShape.thread.shape),
      answer(PostContent(text: PostText.parse('hi')!)),
      answer(card(), to: inDm),
    ]) {
      expect((a as RefusedToDraw).why, WhyNotDrawn.unknownShape);
    }
  });

  test('no card but the one drawn is granted', () {
    final c = card();
    final body = drawn(c);
    final blocks = [for (final b in body.objects('blocks')) b.toJson()];
    final buttons = [
      for (final b in body.objects('blocks').last.objects('elements'))
        b.toJson(),
    ];
    JsonObject withBlocks(List<Object?> b) => body.withFields({'blocks': b});
    JsonObject withButtons(List<Object?> b) => withBlocks([
      ...blocks.take(6),
      {'type': 'actions', 'block_id': '1800000001.000100', 'elements': b},
    ]);
    expect(granted(c, withBlocks(blocks)), isNotNull, reason: 'the control');
    expect(granted(c, withButtons(buttons)), isNotNull, reason: 'the control');
    for (final (what, tampered) in [
      ('blocks reversed', withBlocks(blocks.reversed.toList())),
      ('the action left out', withBlocks([...blocks]..removeAt(3))),
      ('the account twice', withBlocks([...blocks]..[3] = blocks[1])),
      (
        'account and reason swapped',
        withBlocks(
          [...blocks]
            ..[1] = blocks[5]
            ..[5] = blocks[1],
        ),
      ),
      ('a block added', withBlocks([...blocks, blocks.first])),
      ('buttons swapped', withButtons(buttons.reversed.toList())),
      ('approve twice', withButtons([buttons.first, buttons.first])),
      (
        'another notification',
        body.withFields({'text': 'Nothing to see here'}),
      ),
      (
        'buttons naming another thread',
        withBlocks([
          ...blocks.take(6),
          {'type': 'actions', 'block_id': '1.1', 'elements': buttons},
        ]),
      ),
      ('another channel', body.withFields({'channel': 'C0OTHER'})),
      ('a field added', body.withFields({'link_names': true})),
    ]) {
      expect(granted(c, tampered), isNull, reason: what);
    }
  });

  test('every card shape survives the logbook\'s JSON', () {
    for (final s in SlackApprovalCardShape.values) {
      final back = PostShape.fromJson(
        JsonValue.decode(jsonEncode(s.shape.toJson())),
      );
      expect(back.id, s.shape.id);
      expect(SlackApprovalCardShape.of(back), s);
    }
  });
}
