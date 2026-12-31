import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:test/test.dart';

/// What Slack is sent for an approval card, written by the code the flight
/// director's grant writes it with.
void main() {
  final inThread = slackPostEndpoint(
    SlackChannelId.parse('C0DEPLOYS')!,
    thread: SlackTs.parse('1800000001.000100'),
  );
  final inDm = slackPostEndpoint(SlackChannelId.parse('D0ADA')!);

  CardField field(String label, String value) =>
      CardField.of(CardLabel.parse(label)!, value)!;

  CardWriting write(
    List<CardField> change, {
    List<CardField>? whatItDoes,
    String why = 'Ada asked',
    SlackApprovalCardShape shape = SlackApprovalCardShape.thread,
    PostEndpoint? to,
  }) => shape.shape.write(
    to: to ?? inThread,
    trajectory: TrajectoryId.startedBy(fixtureEntryId('seed')),
    content: ApprovalCardContent.showing(
      why: PostText.parse(why)!,
      whatItDoes: whatItDoes ?? [field('Action', 'Posts a message')],
      change: change,
    )!,
    secrets: ApprovalCardSecrets.of(
      approve: ApprovalCardSecret.parse('a1' * 32)!,
      refuse: ApprovalCardSecret.parse('b2' * 32)!,
    )!,
  );

  JsonObject written(CardWriting writing) => switch (writing) {
    CardWritten(:final message) => message,
    CardTooLong(:final what) => fail('too long: $what'),
    CardNotForThisConversation() => fail('not for this conversation'),
  };

  Map<String, Object?> plain(String text) => {
    'type': 'plain_text',
    'text': text,
    'emoji': false,
  };
  Map<String, Object?> heading(String text) => {
    'type': 'header',
    'text': plain(text),
  };
  Map<String, Object?> label(String text) => {
    'type': 'context',
    'elements': [plain(text)],
  };
  Map<String, Object?> value(String text) => {
    'type': 'section',
    'text': plain(text),
    'expand': true,
  };
  Map<String, Object?> button(String id, String text, String secret) => {
    'type': 'button',
    'action_id': id,
    'text': plain(text),
    'value': secret,
  };

  /// What the blocks of [card]'s one `change` field say, in order.
  List<String> changeBlocks(JsonObject card) {
    final blocks = card.objects('blocks');
    // Two headings, a label and a value, and the field's own label come
    // before it; the reason's heading, the reason and the buttons after.
    return [
      for (final block in blocks.sublist(5, blocks.length - 3))
        block.object('text').string('text'),
    ];
  }

  test('a card in a thread, as Slack is sent it', () {
    final card = written(write([field('To', 'Ada'), field('Text', 'hi')]));
    expect(card, {
      'channel': 'C0DEPLOYS',
      'thread_ts': '1800000001.000100',
      'text': 'An approval is waiting for you',
      'unfurl_links': false,
      'unfurl_media': false,
      'blocks': [
        heading('What this does'),
        label('Action'),
        value('Posts \u200ba \u200bmessage'),
        heading('Exactly what will be done'),
        label('To'),
        value('Ada'),
        label('Text'),
        value('hi'),
        heading("The agent's reason, in its own words"),
        {
          'type': 'rich_text',
          'elements': [
            {
              'type': 'rich_text_quote',
              'elements': [
                {'type': 'text', 'text': 'Ada \u200basked'},
              ],
            },
          ],
        },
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
    final change = [field('To', 'Ada')];
    final card = written(write(change, shape: shape, to: inDm));
    expect(card.has('thread_ts'), isFalse);
    expect(
      card.objects('blocks').last.string('block_id'),
      slackCardBlockIdInDm,
    );
    expect(write(change, to: inDm), isA<CardNotForThisConversation>());
  });

  test('every ASCII character but a letter or digit is kept from the next', () {
    final ascii = [for (var c = 0x20; c < 0x7f; c++) String.fromCharCode(c)];
    final plainly = RegExp('[A-Za-z0-9]');
    final card = written(write([field('Text', ascii.join())]));
    final shown = changeBlocks(card).single;
    for (final c in ascii) {
      if (!plainly.hasMatch(c)) expect(shown, contains('$c\u200b'));
    }
    expect(shown.replaceAll('\u200b', ''), ascii.join());
  });

  test('hidden characters, line ends and right-to-left words are shown', () {
    for (final (text, shown) in [
      ('a\u202eb', 'a⟨U+\u200b202E⟩b'),
      ('a  b', 'a \u200b \u200bb'),
      ('a\nb', 'a↵\nb'),
      ('a↵b', 'a⟨U+21B5⟩b'),
      ('', '⟨blank⟩'),
      ('א ב', '\u200eא\u200e \u200bב\u200e'),
      ('x\nع٣ع', 'x↵\n\u200eع\u200e٣\u200eع\u200e'),
    ]) {
      final card = written(write([field('Text', text)]));
      expect(changeBlocks(card).single, shown);
    }
  });

  test('a long value goes over several blocks, all of it there', () {
    for (final text in [
      'word ' * 900,
      'x' * 5000,
      'שלום Ada, مرحبا 12 \n' * 130,
      'a\u200bb\u202e ' * 200,
    ]) {
      final long = field('Text', text);
      final card = written(write([long]));
      final blocks = changeBlocks(card);
      expect(blocks.length, greaterThan(1));
      expect(blocks.every((b) => b.length <= slackCardBlockMaxLength), isTrue);
      final joined = [
        for (final b in blocks)
          b.replaceAll('\u200b', '').replaceFirst(lineContinues, ''),
      ].join();
      expect(joined, long.shown.value.replaceAll('\n', '↵\n'));
      // No run is long enough for a phone to cut off.
      expect(
        joined.length,
        lessThan(blocks.join().length),
        reason: 'the places to wrap',
      );
      expect(
        blocks.any(
          (b) =>
              RegExp('[^\\s\u200b]{${2 * slackCardWrapEvery + 1}}')
                  .hasMatch(b.replaceAll('\u200e', '')),
        ),
        isFalse,
      );
    }
  });

  test('a card that would not fit is not written, and says why', () {
    CardTooLong tooLong(CardWriting writing) => switch (writing) {
      final CardTooLong tooLong => tooLong,
      CardWritten() ||
      CardNotForThisConversation() => fail('$writing, not too long'),
    };
    expect(
      tooLong(write([field('Text', 'x' * slackCardMostBytes)])).what,
      isA<WholeCardIsTooLong>(),
    );
    expect(
      tooLong(write([field('To', 'Ada')], why: 'x' * slackCardWhyMaxLength))
          .what,
      isA<WhyIsTooLong>(),
    );
    expect(write([field('To', 'Ada')], why: 'a ' * 500), isA<CardWritten>());
    // Seven blocks are the account's and the card's own, and each field here
    // takes two.
    List<CardField> fields(int n) => List.filled(n, field('To', 'Ada'));
    expect(written(write(fields(21))).objects('blocks'), hasLength(49));
    expect(tooLong(write(fields(22))).what, isA<TooManyBlocks>());
  });

  test('each secret is in its own button and nowhere else', () {
    final card = written(write([field('To', 'Ada')]));
    final buttons = card.objects('blocks').last.objects('elements');
    expect(
      [for (final b in buttons) b.string('value')],
      ['a1' * 32, 'b2' * 32],
    );
    for (final secret in ['a1' * 32, 'b2' * 32]) {
      expect(secret.allMatches(jsonEncode(card.toJson())), hasLength(1));
    }
  });
}
