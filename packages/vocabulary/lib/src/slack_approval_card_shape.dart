import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnsweredCardShape,
        ApprovalCardShape,
        CardButton,
        LiveTextShape,
        NoticeShape,
        OrdinaryPostShape,
        PostShape;

import 'slack_answered_card_shape.dart';
import 'slack_card_words.dart';
import 'slack_ids.dart' show SlackActionId;
import 'slack_post_shape.dart';

/// The `block_id` of a card's buttons in a DM. In a thread it is the thread's
/// `ts`: a press brings back its button's `block_id`, while Slack doesn't say
/// a press names the thread its message is in.
const slackCardBlockIdInDm = 'approval_card_in_dm';

/// A card's top-level `text`: what a notification on a phone shows, and what a
/// screen reader reads instead of the blocks. A notification on a computer
/// takes its text from the blocks first, so it may show some of the card.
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
      'escapeTables': slackCardEscapeTables,
      'mostBytes': slackCardMostBytes,
      'body': slackObject({
        'channel': {'pinned': slackChannelPin.value},
        if (inThread) 'thread_ts': {'pinned': slackThreadPin.value},
        'text': slackFixed(slackCardNotification),
        'unfurl_links': slackFixed(false),
        'unfurl_media': slackFixed(false),
        'blocks': {
          'listOfAtMost': {
            'most': slackCardMostBlocks,
            'items': [
              ...slackCardWords,
              slackObject({
                'type': slackFixed('actions'),
                'block_id': inThread
                    ? {'pinned': slackThreadPin.value}
                    : slackFixed(slackCardBlockIdInDm),
                'elements': {
                  'list': [
                    for (final b in SlackCardButton.values)
                      slackObject({
                        'type': slackFixed('button'),
                        'action_id': slackFixed('${b.actionId}'),
                        'text': slackFixed({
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

  /// The shape this card changes to once it is answered or times out.
  SlackAnsweredCardShape get answered => switch (this) {
    SlackApprovalCardShape.thread => SlackAnsweredCardShape.thread,
    SlackApprovalCardShape.directMessage =>
      SlackAnsweredCardShape.directMessage,
  };

  /// This shape, read from [json] as the flight director reads it.
  ApprovalCardShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values)
      switch (PostShape.fromJson(JsonValue.parse(s.json))) {
        final ApprovalCardShape shape => shape,
        AnsweredCardShape() ||
        LiveTextShape() ||
        NoticeShape() ||
        OrdinaryPostShape() => throw StateError('$s is not a card'),
      },
  ];
}
