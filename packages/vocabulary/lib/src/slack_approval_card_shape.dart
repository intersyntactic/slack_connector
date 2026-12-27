import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show CardButton, PostShape;

import 'slack_ids.dart' show SlackActionId;
import 'slack_post_shape.dart';

/// What keeps a character apart from the next, unseen, in the agent's reason.
/// It takes no part in the order words are shown in, so a reason in Arabic or
/// Hebrew reads as its writer meant.
///
/// Slack may read `&lt;`, `<!date^...>`, `:emoji:`, `@here` or `~struck~` as
/// something other than its characters. A character that isn't part of what
/// one would start stops that. It is the shape's alone: a card's texts show
/// one of their own as a mark.
const _zeroWidthSpace = '\u200b';

/// [_zeroWidthSpace]'s part in the account and the action, where it is also
/// what keeps words in the order they are in. Two Arabic or Hebrew words, or
/// numbers after one, are shown in each other's place across a space,
/// punctuation or a zero-width space; this reads left to right, so they
/// aren't.
const _leftToRightMark = '\u200e';

/// The escape table for the agent's reason on a card: each punctuation
/// character is kept apart from the next.
const slackCardReasonTable = 'reason';

/// The escape table for a card's account and action, which must read exactly
/// as written, in order: each punctuation character and space is kept apart
/// from the next, and each digit from the one before, so no words or numbers
/// swap places and no run of spaces shrinks to one; each line end is marked `↵`, so a value can't pass for a line of its
/// own, and the next line starts left to right; and a `↵` in the text is
/// shown by its code point, so it can't pass for a line end.
///
/// A text's first line must start with a left-to-right character of its own,
/// and a symbol [_punctuationThen] doesn't list can still swap the Arabic or
/// Hebrew words either side of it.
const slackCardExactTable = 'exact';

/// The `block_id` of a card's buttons in a DM. In a thread it is the thread's
/// `ts`: a press brings back its button's `block_id`, while Slack doesn't say
/// a press names the thread its message is in.
const slackCardBlockIdInDm = 'approval_card_in_dm';

/// The most UTF-16 code units each text of a card holds, once escaped. Slack
/// takes at most 3,000 characters in a section.
const slackCardMaxLengths = (whatItDoes: 2000, change: 3000, why: 1000);

/// The headings of a card, above the text each names.
const slackCardHeadings = (
  whatItDoes: 'What this does',
  change: 'Exactly what will be done',
  why: "The agent's reason, in its own words",
);

/// What a notification shows for a card. Its texts are only in its blocks,
/// where a person deciding reads them whole.
const slackCardNotification = 'An approval is waiting for you';

/// A card's buttons, as Slack shows them and as a press names them.
enum SlackCardButton {
  approve(CardButton.approve, 'Approve', 'approval_card_approve'),
  refuse(CardButton.refuse, 'Refuse', 'approval_card_refuse');

  const SlackCardButton(this.button, this.label, this._actionId);

  final CardButton button;

  final String label;

  final String _actionId;

  /// The `action_id` a press on this button comes back with.
  SlackActionId get actionId => SlackActionId.parse(_actionId)!; // not empty

  /// The button a press naming [id] pressed; null for one no card has.
  static SlackCardButton? of(SlackActionId id) {
    for (final b in values) {
      if (b.actionId == id) return b;
    }
    return null;
  }
}

/// Each of Slack's approval card shapes: a card a person presses Approve or
/// Refuse on, in one message in a thread or a DM. It shows the flight
/// director's account of the action, the action exactly as it will be
/// granted, then the agent's reason, each whole and under a fixed heading.
/// The agent's words come last, in a quote, so they can't pass for the
/// account above them.
///
/// The account and the action are `plain_text`, never `mrkdwn`, in sections
/// that always show in full.
enum SlackApprovalCardShape {
  /// A reply in a thread.
  thread(inThread: true),

  /// A top-level message in a DM.
  directMessage(inThread: false);

  const SlackApprovalCardShape({required this.inThread});

  /// Whether this shape pins `thread_ts`.
  final bool inThread;

  /// This shape as JSON, the data Nick signs off.
  JsonObject get json => JsonObject.of({
    'platform': slackPlatform.value,
    'driver': slackPostDriver,
    'webRequests': slackChatPostMessageJson,
    'escapeTables': {
      slackCardReasonTable: _punctuationThen(_zeroWidthSpace),
      slackCardExactTable: {
        ..._punctuationThen(_leftToRightMark),
        // Both marks: a browser joins spaces across a left-to-right mark.
        ' ': ' $_zeroWidthSpace$_leftToRightMark',
        for (final digit in _digitsFrom([0x30, 0x6f0]))
          digit: '$_leftToRightMark$digit',
        // These, and the separators written inside such a number, take their
        // place from the word after them too.
        for (final digit in [
          ..._digitsFrom([0x660]),
          '\u066b',
          '\u066c',
        ])
          digit: '$_leftToRightMark$digit$_leftToRightMark',
        '\n': '↵\n$_leftToRightMark',
        '↵': '⟨U+21B5⟩',
      },
    },
    'templates': {
      'message': _object({
        'channel': {'pinned': slackChannelPin.value},
        if (inThread) 'thread_ts': {'pinned': slackThreadPin.value},
        'text': _literal(slackCardNotification),
        'unfurl_links': _literal(false),
        'unfurl_media': _literal(false),
        'blocks': _inOrder([
          'what_heading',
          'what',
          'change_heading',
          'change',
          'why_heading',
          'why',
          'buttons',
        ]),
      }),
      'what_heading': _heading(slackCardHeadings.whatItDoes),
      'what': _wholeSection('whatItDoes', slackCardMaxLengths.whatItDoes),
      'change_heading': _heading(slackCardHeadings.change),
      'change': _wholeSection('change', slackCardMaxLengths.change),
      'why_heading': _heading(slackCardHeadings.why),
      'why': _object({
        'type': _literal('rich_text'),
        'elements': _inOrder(['why_quote']),
      }),
      'why_quote': _object({
        'type': _literal('rich_text_quote'),
        'elements': _inOrder(['why_run']),
      }),
      'why_run': _object({
        'type': _literal('text'),
        'text': _text('why', slackCardReasonTable, slackCardMaxLengths.why),
      }),
      'buttons': _object({
        'type': _literal('actions'),
        'block_id': inThread
            ? {'pinned': slackThreadPin.value}
            : _literal(slackCardBlockIdInDm),
        'elements': _inOrder([
          for (final b in SlackCardButton.values) 'button_${b.button.wire}',
        ]),
      }),
      for (final b in SlackCardButton.values)
        'button_${b.button.wire}': _object({
          'type': _literal('button'),
          'action_id': _literal('${b.actionId}'),
          'text': _literal({
            'type': 'plain_text',
            'text': b.label,
            'emoji': false,
          }),
          'value': {'cardSecret': b.button.wire},
        }),
    },
    'body': 'message',
    // A press names one message.
    'maxRequestsPerPost': 1,
  });

  /// This shape, read from [json] as the flight director reads it.
  PostShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values) PostShape.fromJson(JsonValue.parse(s.json)),
  ];

  /// The Slack card shape [shape] is; null when it is none of them.
  static SlackApprovalCardShape? of(PostShape shape) {
    for (final s in values) {
      if (s.shape == shape) return s;
    }
    return null;
  }
}

/// Each ASCII punctuation character, and the commonest others, followed by
/// [mark].
Map<String, String> _punctuationThen(String mark) => {
  for (final c in [
    for (var code = 0x21; code < 0x7f; code++)
      if (!_letterOrDigit.hasMatch(String.fromCharCode(code)))
        String.fromCharCode(code),
    // Latin punctuation and symbols, and arrows; then the Arabic comma
    // and percent sign. Arabic's and Hebrew's other marks are read as letters
    // of the words they join, so need nothing.
    ...'¡¢£¤¥¦§¨©«¬®¯°±´¶·¸»¿×÷‐‑‒–—―‘’‚“”„†‡•…‰‹›⁄€№™←↑→↓↔⇐⇒⇔−∞≈≠≤≥'.split(''),
    '\u060c',
    '\u066a',
  ])
    c: '$c$mark',
};

/// The ten digits from each of [zeros], whose place is otherwise taken from
/// the word before them.
List<String> _digitsFrom(List<int> zeros) => [
  for (final zero in zeros)
    for (var digit = 0; digit < 10; digit++) String.fromCharCode(zero + digit),
];

final _letterOrDigit = RegExp(r'[A-Za-z0-9]');

Map<String, Object?> _literal(Object? value) => {'literal': value};

Map<String, Object?> _object(Map<String, Object?> fields) => {'object': fields};

/// A list of exactly these templates, one each, in this order.
Map<String, Object?> _inOrder(List<String> templates) => {
  'listInOrder': templates,
};

Map<String, Object?> _heading(String text) => _literal({
  'type': 'header',
  'text': {'type': 'plain_text', 'text': text, 'emoji': false},
});

/// A slot holding the approved text [source], whole, escaped by [table].
Map<String, Object?> _text(String source, String table, int maxLength) => {
  'text': {
    'escape': table,
    'maxLength': maxLength,
    'nonEmpty': true,
    'source': source,
  },
};

/// A `section` showing the approved text [source] exactly and in full: a
/// longer one may otherwise be folded behind "See more".
Map<String, Object?> _wholeSection(String source, int maxLength) => _object({
  'type': _literal('section'),
  'text': _object({
    'type': _literal('plain_text'),
    'text': _text(source, slackCardExactTable, maxLength),
    'emoji': _literal(false),
  }),
  'expand': _literal(true),
});
