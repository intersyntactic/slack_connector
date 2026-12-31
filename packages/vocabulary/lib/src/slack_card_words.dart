import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show CardFields;

import 'slack_kept_apart.dart';

/// The escape table for the agent's reason on a card: each punctuation
/// character is kept apart from the next.
const slackCardReasonTable = 'reason';

/// The escape table for a field's value, which must read exactly as written:
/// each punctuation character and space is kept apart from the next, so no
/// run of spaces shrinks to one; each line end is marked `↵`, so it can't
/// pass for the end of the value; and a `↵` in the text is shown by its code
/// point, so it can't pass for a line end.
const slackCardExactTable = 'exact';

/// The most UTF-16 code units of a value one block shows, once escaped and
/// with its places to wrap: the most Slack takes in a section. A longer value
/// goes over several blocks.
const slackCardBlockMaxLength = 3000;

/// The most UTF-16 code units of the agent's reason, once escaped and with
/// its places to wrap, one of which goes before each word: room for about
/// 1,000 characters of the shortest words.
const slackCardWhyMaxLength = 1500;

/// The most blocks a card has: one fewer than Slack takes in a message, since
/// two blocks take the place of its buttons once it is answered.
const slackCardMostBlocks = 49;

/// The most bytes of UTF-8 a card's JSON may be. Slack refuses a message
/// whose blocks are too long together (`msg_blocks_too_long`) and doesn't say
/// how long that is, so this is a guess on the short side.
const slackCardMostBytes = 12000;

/// After how many characters a run with no space gets a place to wrap: as
/// many of the widest Latin letter as fit across a small phone.
const slackCardWrapEvery = 16;

/// The headings of a card, above what each names.
const slackCardHeadings = (
  whatItDoes: 'What this does',
  change: 'Exactly what will be done',
  why: "The agent's reason, in its own words",
  result: 'How this ended',
);

/// The tables a card's texts are escaped by, before and after it is answered.
final slackCardEscapeTables = {
  slackCardReasonTable: slackKeptApart,
  slackCardExactTable: {
    ...slackKeptApart,
    // A browser shows a run of spaces as one.
    ' ': ' \u200b',
    '\n': '↵\n',
    '↵': '⟨U+21B5⟩',
  },
};

/// What a card says, as the entries of its list of blocks: the flight
/// director's account, the action, and the agent's reason. A card says them
/// the same way before and after it is answered.
final slackCardWords = [
  slackCardHeading(slackCardHeadings.whatItDoes),
  _eachField(CardFields.whatItDoes),
  slackCardHeading(slackCardHeadings.change),
  _eachField(CardFields.change),
  slackCardHeading(slackCardHeadings.why),
  _why,
];

/// Exactly [value], as a shape's JSON writes it.
Map<String, Object?> slackFixed(Object? value) => {'fixed': value};

/// An object of these parts, as a shape's JSON writes it.
Map<String, Object?> slackObject(Map<String, Object?> fields) => {
  'object': fields,
};

/// A heading of a card, large and bold.
Map<String, Object?> slackCardHeading(String text) => slackFixed({
  'type': 'header',
  'text': {'type': 'plain_text', 'text': text, 'emoji': false},
});

/// A `plain_text` object showing [text], a part.
Map<String, Object?> _plainText(Map<String, Object?> text) => slackObject({
  'type': slackFixed('plain_text'),
  'text': text,
  'emoji': slackFixed(false),
});

/// Each of [fields]: its label, then its whole value over as many sections as
/// it takes. A long section may otherwise be folded behind "See more".
Map<String, Object?> _eachField(CardFields fields) => {
  'eachField': {
    'of': fields.wire,
    'show': [
      slackObject({
        'type': slackFixed('context'),
        'elements': {
          'list': [
            _plainText({'fieldLabel': <String, Object?>{}}),
          ],
        },
      }),
      {
        'valueInBlocks': slackObject({
          'type': slackFixed('section'),
          'text': _plainText({
            'textBlock': slackCardStyle(
              slackCardExactTable,
              slackCardBlockMaxLength,
            ),
          }),
          'expand': slackFixed(true),
        }),
      },
    ],
  },
};

/// The agent's reason, in a quote of its own.
final _why = slackObject({
  'type': slackFixed('rich_text'),
  'elements': {
    'list': [
      slackObject({
        'type': slackFixed('rich_text_quote'),
        'elements': {
          'list': [
            slackObject({
              'type': slackFixed('text'),
              'text': {
                'why': slackCardStyle(
                  slackCardReasonTable,
                  slackCardWhyMaxLength,
                ),
              },
            }),
          ],
        },
      }),
    ],
  },
});

/// How a card's text is written: escaped by [table], and at most [maxLength].
Map<String, Object?> slackCardStyle(String table, int maxLength) => {
  'escape': table,
  'maxLength': maxLength,
  'wrapEvery': slackCardWrapEvery,
};
