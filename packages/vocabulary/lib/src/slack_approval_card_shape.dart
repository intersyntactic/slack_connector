import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        ApprovalCardShape,
        CardButton,
        CardFields,
        LiveTextShape,
        NoticeShape,
        OrdinaryPostShape,
        PostShape;

import 'slack_ids.dart' show SlackActionId;
import 'slack_kept_apart.dart';
import 'slack_post_shape.dart';

/// The escape table for the agent's reason on a card: each punctuation
/// character is kept apart from the next.
const _reasonTable = 'reason';

/// The escape table for a field's value, which must read exactly as written:
/// each punctuation character and space is kept apart from the next, so no
/// run of spaces shrinks to one; each line end is marked `↵`, so it can't
/// pass for the end of the value; and a `↵` in the text is shown by its code
/// point, so it can't pass for a line end.
const _exactTable = 'exact';

/// The `block_id` of a card's buttons in a DM. In a thread it is the thread's
/// `ts`: a press brings back its button's `block_id`, while Slack doesn't say
/// a press names the thread its message is in.
const slackCardBlockIdInDm = 'approval_card_in_dm';

/// The most UTF-16 code units of a value one block shows, once escaped and
/// with its places to wrap: the most Slack takes in a section. A longer value
/// goes over several blocks.
const slackCardBlockMaxLength = 3000;

/// The most UTF-16 code units of the agent's reason, once escaped and with
/// its places to wrap, one of which goes before each word: room for about
/// 1,000 characters of the shortest words.
const slackCardWhyMaxLength = 1500;

/// The most blocks a card has: the most Slack takes in a message.
const slackCardMostBlocks = 50;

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
/// Refuse on, in one message in a thread or a DM. The flight director fills
/// it in: its account of the action, the action exactly as it will be
/// granted, then the agent's reason, each under a fixed heading. The agent's
/// words come last, in a quote, so they can't pass for the account.
///
/// Each kind of line has a look of its own, which no text can put on: a
/// heading is a `header`, large and bold; a field's label is a `context`,
/// small and grey; and its value is `plain_text`, never `mrkdwn`, in sections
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
    'approvalCard': {
      'escapeTables': {
        _reasonTable: slackKeptApart,
        _exactTable: {
          ...slackKeptApart,
          // A browser shows a run of spaces as one.
          ' ': ' \u200b',
          '\n': '↵\n',
          '↵': '⟨U+21B5⟩',
        },
      },
      'mostBytes': slackCardMostBytes,
      'body': _object({
        'channel': {'pinned': slackChannelPin.value},
        if (inThread) 'thread_ts': {'pinned': slackThreadPin.value},
        'text': _fixed(slackCardNotification),
        'unfurl_links': _fixed(false),
        'unfurl_media': _fixed(false),
        'blocks': {
          'listOfAtMost': {
            'most': slackCardMostBlocks,
            'items': [
              _heading(slackCardHeadings.whatItDoes),
              _eachField(CardFields.whatItDoes),
              _heading(slackCardHeadings.change),
              _eachField(CardFields.change),
              _heading(slackCardHeadings.why),
              _why,
              _object({
                'type': _fixed('actions'),
                'block_id': inThread
                    ? {'pinned': slackThreadPin.value}
                    : _fixed(slackCardBlockIdInDm),
                'elements': {
                  'list': [
                    for (final b in SlackCardButton.values)
                      _object({
                        'type': _fixed('button'),
                        'action_id': _fixed('${b.actionId}'),
                        'text': _fixed({
                          'type': 'plain_text',
                          'text': b.label,
                          'emoji': false,
                        }),
                        'value': {'cardSecret': b.button.wire},
                      }),
                  ],
                },
              }),
            ],
          },
        },
      }),
    },
  });

  /// This shape, read from [json] as the flight director reads it.
  ApprovalCardShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values)
      switch (PostShape.fromJson(JsonValue.parse(s.json))) {
        final ApprovalCardShape shape => shape,
        LiveTextShape() ||
        NoticeShape() ||
        OrdinaryPostShape() => throw StateError('$s is not a card'),
      },
  ];
}

Map<String, Object?> _fixed(Object? value) => {'fixed': value};

Map<String, Object?> _object(Map<String, Object?> fields) => {'object': fields};

Map<String, Object?> _heading(String text) => _fixed({
  'type': 'header',
  'text': {'type': 'plain_text', 'text': text, 'emoji': false},
});

/// A `plain_text` object showing [text], a part.
Map<String, Object?> _plainText(Map<String, Object?> text) => _object({
  'type': _fixed('plain_text'),
  'text': text,
  'emoji': _fixed(false),
});

/// Each of [fields]: its label, then its whole value over as many sections as
/// it takes. A long section may otherwise be folded behind "See more".
Map<String, Object?> _eachField(CardFields fields) => {
  'eachField': {
    'of': fields.wire,
    'show': [
      _object({
        'type': _fixed('context'),
        'elements': {
          'list': [
            _plainText({'fieldLabel': <String, Object?>{}}),
          ],
        },
      }),
      {
        'valueInBlocks': _object({
          'type': _fixed('section'),
          'text': _plainText({
            'textBlock': _style(_exactTable, slackCardBlockMaxLength),
          }),
          'expand': _fixed(true),
        }),
      },
    ],
  },
};

/// The agent's reason, in a quote of its own.
final _why = _object({
  'type': _fixed('rich_text'),
  'elements': {
    'list': [
      _object({
        'type': _fixed('rich_text_quote'),
        'elements': {
          'list': [
            _object({
              'type': _fixed('text'),
              'text': {'why': _style(_reasonTable, slackCardWhyMaxLength)},
            }),
          ],
        },
      }),
    ],
  },
});

Map<String, Object?> _style(String table, int maxLength) => {
  'escape': table,
  'maxLength': maxLength,
  'wrapEvery': slackCardWrapEvery,
};
