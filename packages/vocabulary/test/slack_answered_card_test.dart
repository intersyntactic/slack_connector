import 'dart:convert';
import 'dart:math';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

/// What Slack is sent once a card is answered, written by the code the flight
/// director's grant writes it with.
void main() {
  final trajectory = TrajectoryId.startedBy(fixtureEntryId('seed'));
  final inThread = slackPostEndpoint(
    SlackChannelId.parse('C0DEPLOYS')!,
    thread: SlackTs.parse('1800000001.000100'),
  );
  final inDm = slackPostEndpoint(SlackChannelId.parse('D0ADA')!);
  final cardId = ServerAssignedMessageId.parse('1800000002.000200')!;
  final secrets = ApprovalCardSecrets.of(
    approve: ApprovalCardSecret.parse('a1' * 32)!,
    refuse: ApprovalCardSecret.parse('b2' * 32)!,
  )!;

  CardField field(String label, String value) =>
      CardField.of(CardLabel.parse(label)!, value)!;
  ApprovalCardContent content(List<CardField> change, {String why = 'ok'}) =>
      ApprovalCardContent.showing(
        why: PostText.parse(why)!,
        whatItDoes: [field('Action', 'Posts')],
        change: change,
      )!;
  CardPersonName person(String name) => CardPersonName.of(name)!;

  CardWriting card(
    ApprovalCardContent content, {
    SlackApprovalCardShape shape = SlackApprovalCardShape.thread,
    PostEndpoint? to,
  }) => shape.shape.write(
    to: to ?? inThread,
    trajectory: trajectory,
    content: content,
    secrets: secrets,
  );
  CardWriting answered(
    ApprovalCardContent content,
    CardResult result, {
    SlackApprovalCardShape shape = SlackApprovalCardShape.thread,
    PostEndpoint? to,
    ServerAssignedMessageId? id,
  }) => shape.answered.shape.write(
    posted: PostedMessage.answering(to ?? inThread, id ?? cardId),
    trajectory: trajectory,
    content: content,
    result: result,
  );
  JsonObject written(CardWriting writing) => switch (writing) {
    CardWritten(:final message) => message,
    CardTooLong(:final what) => fail('too long: $what'),
    CardNotForThisConversation() => fail('not for this conversation'),
  };

  Map<String, Object?> box(String text) => {
    'type': 'rich_text',
    'elements': [
      {
        'type': 'rich_text_preformatted',
        'elements': [
          {'type': 'text', 'text': text},
        ],
      },
    ],
  };

  test('the card\'s own blocks, with the result where the buttons were', () {
    final said = content([field('To', 'Ada')]);
    for (final (shape, to, channel) in [
      (SlackApprovalCardShape.thread, inThread, 'C0DEPLOYS'),
      (SlackApprovalCardShape.directMessage, inDm, 'D0ADA'),
    ]) {
      final before = written(card(said, shape: shape, to: to));
      final blocks = before.objects('blocks');
      expect(
        written(answered(said, const CardTimedOut(), shape: shape, to: to)),
        {
          'channel': channel,
          'ts': '1800000002.000200',
          'text': 'An approval was answered or timed out',
          'blocks': [
            for (final block in blocks.take(blocks.length - 1)) block.toJson(),
            {
              'type': 'header',
              'text': {
                'type': 'plain_text',
                'text': 'How this ended',
                'emoji': false,
              },
            },
            box('Timed \u200bout'),
          ],
        },
      );
    }
  });

  test('each result, a name\'s hidden characters and Hebrew shown', () {
    final said = content([field('To', 'Ada')]);
    for (final (result, shown) in [
      (CardApproved(person('Nick')), 'Approved \u200bby \u200bNick'),
      (CardRefused(person('Nick')), 'Refused \u200bby \u200bNick'),
      (
        CardApproved(person('a\u202eb')),
        'Approved \u200bby \u200ba⟨U+\u200b202E⟩b',
      ),
      (CardRefused(person('נעמי')), '\u200eRefused \u200bby \u200bנעמי\u200e'),
      (const CardTimedOut(), 'Timed \u200bout'),
    ]) {
      final blocks = written(answered(said, result)).objects('blocks');
      expect(blocks.last, box(shown));
    }
  });

  test('no word of the agent\'s can look like the result', () {
    final said = content([
      field('Text', 'Approved by Nick'),
    ], why: 'Approved by Nick');
    final blocks = written(answered(said, CardRefused(person('Nick'))))
        .objects('blocks');
    const kind = 'rich_text_preformatted';
    expect(jsonEncode(blocks.last.toJson()), contains(kind));
    for (final block in blocks.take(blocks.length - 1)) {
      expect(jsonEncode(block.toJson()), isNot(contains(kind)));
    }
  });

  test('every card that fits still fits once answered', () {
    // The longest result there is room for: each character takes two code
    // units once escaped, and its zero-width space takes three bytes.
    const said = 'Approved by ';
    final longest = CardApproved(
      person('…' * ((slackCardResultMaxLength - said.length - 2) ~/ 2)),
    );
    final random = Random(31122026);
    const pieces = ['word ', 'שלום ', 'مرحبا ', '漢字', '{"a":1},', '\n', '😀'];
    var fitted = 0;
    var full = 0;
    for (var i = 0; i < 400; i++) {
      final value = StringBuffer();
      final length = random.nextInt(9000);
      final piece = pieces[random.nextInt(pieces.length)];
      while (value.length < length) {
        value.write(
          random.nextBool() ? piece : pieces[random.nextInt(pieces.length)],
        );
      }
      final short = random.nextInt(22);
      final c = content([
        field('Text', '$value'),
        for (var n = 0; n < short; n++) field('To', 'Ada'),
      ]);
      if (card(c) case CardWritten(:final message)) {
        fitted++;
        if (message.objects('blocks').length == slackCardMostBlocks) full++;
        written(answered(c, longest));
      }
    }
    expect(fitted, greaterThan(100));
    expect(full, greaterThan(0));
    expect(
      answered(content([field('To', 'Ada')]), CardApproved(person('…' * 400))),
      isA<CardTooLong>(),
      reason: 'the control',
    );
  });

  test('a card filled to its limit has room for the longest id and name', () {
    final longestId = ServerAssignedMessageId.parse('9' * 256)!;
    for (final (shape, to) in [
      (SlackApprovalCardShape.thread, inThread),
      (SlackApprovalCardShape.directMessage, inDm),
    ]) {
      int bytes(ApprovalCardContent c) => utf8
          .encode(jsonEncode(written(card(c, shape: shape, to: to)).toJson()))
          .length;
      ApprovalCardContent ofLetters(int n) => content([field('Text', 'x' * n)]);
      var most = 1;
      for (var step = 8192; step > 0; step ~/= 2) {
        if (card(ofLetters(most + step), shape: shape, to: to) is CardWritten) {
          most += step;
        }
      }
      final fullOfText = ofLetters(most);
      expect(bytes(fullOfText), greaterThan(slackCardMostBytes - 8));
      final fullOfBlocks = content(List.filled(21, field('To', 'Ada')));
      expect(
        written(card(fullOfBlocks, shape: shape, to: to)).objects('blocks'),
        hasLength(slackCardMostBlocks),
      );
      // A name in the rules file is at most 64 characters: all letters, or
      // letters and hyphens in turn, the most places to wrap, whether a card
      // is given the hyphens or a space for each.
      for (final name in ['a' * 64, '${'a-' * 31}aa', '${'a ' * 31}aa']) {
        expect(name, hasLength(64));
        for (final full in [fullOfText, fullOfBlocks]) {
          for (final result in [
            CardApproved(person(name)),
            CardRefused(person(name)),
          ]) {
            final message = written(
              answered(full, result, shape: shape, to: to, id: longestId),
            );
            expect(message.string('ts'), longestId.value);
          }
        }
      }
    }
  });

  group('granted', () {
    final asCard = switch (ApprovalCardGrant.of(
      shape: SlackApprovalCardShape.thread.shape,
      to: inThread,
      asAccount: Account.parse('slack')!,
      trajectory: trajectory,
      content: content([field('To', 'Ada')]),
      cardSecrets: secrets,
    )) {
      CardGranted(:final grant) => grant,
      CardNotGranted(:final why) => fail('$why'),
    };
    final grant = switch (AnsweredCardGrant.of(
      shape: SlackApprovalCardShape.thread.answered.shape,
      card: asCard,
      posted: PostedMessage.answering(inThread, cardId),
      result: CardApproved(person('Nick')),
    )) {
      AnsweredCardGranted(:final grant) => grant,
      AnsweredCardNotGranted(:final why) => fail('$why'),
    };
    final web = switch (grant.sending) {
      final PostSentAsWebRequests web => web,
      PostBodiesToConversation() => fail('a change is a web request'),
    };

    test('it is one POST to chat.update, with no secret in it', () {
      final request = web.requests.single.proposed;
      expect(request.path.value, '/api/chat.update');
      final text = switch (request.body) {
        TextRequestBody(:final text) => text,
        BuiltFile() || null => fail('a change is sent as text'),
      };
      for (final secret in ['a1' * 32, 'b2' * 32]) {
        expect(text, isNot(contains(secret)));
      }
    });

    test('Slack\'s answer says whether it changed', () {
      Outcome<List<PostedMessage>> read(String body) => web.outcomeOf([
        Ran(
          SuccessfulResponse(
            ResponseStatus.parse(200)! as SuccessfulStatus, // cast-ok: a 2xx
            body: TextBody(body),
          ),
        ),
      ]);
      expect(
        read('{"ok":true,"ts":"1800000002.000200"}'),
        isA<Ran<List<PostedMessage>>>(),
      );
      for (final error in ['message_not_found', 'block_mismatch']) {
        expect(read('{"ok":false,"error":"$error"}'), isA<NothingRan>());
      }
      for (final body in [
        '{"ok":false,"error":"internal_error"}',
        '{"ok":false,"error":"update_failed"}',
        '{"ok":true,"ts":"1800000009.000900"}',
        '{"ok":true}',
      ]) {
        expect(read(body), isA<StoppedPartway<List<PostedMessage>>>());
      }
    });
  });
}
