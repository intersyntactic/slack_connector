import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show CardButton, PostShape;

import 'slack_ids.dart' show SlackActionId;
import 'slack_post_shape.dart';

/// What keeps two characters of a card's text apart, unseen. It is the
/// shape's alone: a card's texts show one of their own as a mark.
const _zeroWidthSpace = '\u200b';

/// The escape table for the agent's reason on a card. Slack may read `&lt;`,
/// `<!date^...>`, `:emoji:`, `@here` or a run such as `~struck~` as
/// something other than its characters, so each character that could start
/// one is kept apart from the next.
const slackCardReasonTable = 'reason';

/// The escape table for a card's account and action, which must read exactly
/// as written: [slackCardReasonTable]'s, and each space is kept apart from
/// the next, so a run can't shrink to one; each line end is marked `↵`, so a
/// value can't pass for a line of its own; and a `↵` in the text is shown by
/// its code point, so it can't pass for a line end.
const slackCardExactTable = 'exact';

/// The most UTF-16 code units each text of a card holds, once escaped.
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
/// The texts sit in `rich_text` blocks, which hold text apart from its
/// formatting, never in `mrkdwn`.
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
      slackCardReasonTable: _apart,
      slackCardExactTable: {
        ..._apart,
        ' ': ' $_zeroWidthSpace',
        '\n': '↵\n',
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
      ..._richText(
        'what',
        'rich_text_section',
        source: 'whatItDoes',
        table: slackCardExactTable,
        maxLength: slackCardMaxLengths.whatItDoes,
      ),
      'change_heading': _heading(slackCardHeadings.change),
      ..._richText(
        'change',
        'rich_text_preformatted',
        source: 'change',
        table: slackCardExactTable,
        maxLength: slackCardMaxLengths.change,
      ),
      'why_heading': _heading(slackCardHeadings.why),
      ..._richText(
        'why',
        'rich_text_quote',
        source: 'why',
        table: slackCardReasonTable,
        maxLength: slackCardMaxLengths.why,
      ),
      'buttons': _object({
        'type': _literal('actions'),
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

/// Each character that could start something Slack shows in place of its
/// characters, kept apart from the one after it.
final _apart = {
  for (final c in ['&', '<', '>', ':', '@', '#', '*', '_', '~', '`'])
    c: '$c$_zeroWidthSpace',
};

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

/// The templates of a `rich_text` block named [name], holding one [element]
/// that holds one run: the approved text [source], whole.
Map<String, Object?> _richText(
  String name,
  String element, {
  required String source,
  required String table,
  required int maxLength,
}) => {
  name: _object({
    'type': _literal('rich_text'),
    'elements': _inOrder(['${name}_element']),
  }),
  '${name}_element': _object({
    'type': _literal(element),
    'elements': _inOrder(['${name}_run']),
  }),
  '${name}_run': _object({
    'type': _literal('text'),
    'text': {
      'text': {
        'escape': table,
        'maxLength': maxLength,
        'nonEmpty': true,
        'source': source,
      },
    },
  }),
};
