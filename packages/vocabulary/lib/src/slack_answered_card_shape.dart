import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnsweredCardShape,
        ApprovalCardShape,
        LiveTextShape,
        NoticeShape,
        OrdinaryPostShape,
        PostShape;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show
        CreationReadingRule,
        JsonFieldName,
        JsonKey,
        JsonPath,
        OkField,
        ReasonField,
        RefusingStatus,
        SiteReason;

import 'slack_card_words.dart';
import 'slack_post_shape.dart';

/// The most UTF-16 code units of how a card ended, once escaped and with its
/// places to wrap: room for a name of about 180 characters.
const slackCardResultMaxLength = 400;

/// The most blocks an answered card has: the most Slack takes in a message.
const slackAnsweredCardMostBlocks = 50;

/// The most bytes of UTF-8 an answered card's JSON may be: a card's own most,
/// and room for the longest result, whose characters take 3 bytes at most for
/// each code unit. So any card that fitted still fits once it is answered.
const slackAnsweredCardMostBytes =
    slackCardMostBytes + 3 * slackCardResultMaxLength;

/// What a notification shows for an answered card, and what a screen reader
/// reads, which is not how it ended: a shape says that once, in the blocks.
/// Never left out, since Slack doesn't say that it would then drop the card's
/// own `slackCardNotification`.
const slackAnsweredCardNotification = 'An approval was answered or timed out';

/// Each of Slack's shapes for an approval card once it is answered or times
/// out, which replaces the card for everyone. It says what the card said, in
/// the same blocks, and how it ended where the buttons were.
///
/// How it ended is under a heading, in a `rich_text_preformatted` box. Nothing
/// else on a card is in one, so the agent's reason, or any value, can say
/// `Approved by` but never look like the result.
///
/// The words keep their blocks and their places because Slack refuses to
/// replace a rich text block with another kind (`block_mismatch`).
enum SlackAnsweredCardShape {
  /// Of a card in a thread. `chat.update` takes no `thread_ts`: a message's
  /// `ts` is enough within its channel.
  thread(inThread: true),

  /// Of a card in a DM.
  directMessage(inThread: false);

  const SlackAnsweredCardShape({required this.inThread});

  /// Whether the card's conversation pins `thread_ts`, which this shape then
  /// says it doesn't use.
  final bool inThread;

  /// This shape as JSON, the data Nick signs off.
  JsonObject get json => JsonObject.of({
    'platform': slackPlatform.value,
    'driver': slackPostDriver,
    'webRequests': {
      'address': {
        'base': {'literal': 'https://slack.com/api/'},
        'segments': [
          {'literal': 'chat.update'},
        ],
      },
      'response': _readingRule.toJson(),
    },
    'answeredCard': {
      'escapeTables': slackCardEscapeTables,
      'mostBytes': slackAnsweredCardMostBytes,
      if (inThread) 'pinsNotUsed': [slackThreadPin.value],
      'body': slackObject({
        'channel': {'pinned': slackChannelPin.value},
        'ts': {'changedMessage': <String, Object?>{}},
        'text': slackFixed(slackAnsweredCardNotification),
        'blocks': {
          'listOfAtMost': {
            'most': slackAnsweredCardMostBlocks,
            'items': [
              ...slackCardWords,
              slackCardHeading(slackCardHeadings.result),
              _result,
            ],
          },
        },
      }),
    },
  });

  /// This shape, read from [json] as the flight director reads it.
  AnsweredCardShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values)
      switch (PostShape.fromJson(JsonValue.parse(s.json))) {
        final AnsweredCardShape shape => shape,
        ApprovalCardShape() ||
        LiveTextShape() ||
        NoticeShape() ||
        OrdinaryPostShape() => throw StateError('$s is not an answered card'),
      },
  ];
}

/// How the card ended, in a box of its own.
final _result = slackObject({
  'type': slackFixed('rich_text'),
  'elements': {
    'list': [
      slackObject({
        'type': slackFixed('rich_text_preformatted'),
        'elements': {
          'list': [
            slackObject({
              'type': slackFixed('text'),
              'text': {
                'result': slackCardStyle(
                  slackCardReasonTable,
                  slackCardResultMaxLength,
                ),
              },
            }),
          ],
        },
      }),
    ],
  },
});

/// How Slack's answer to `chat.update` is read: a 429, or `"ok": false` with
/// one of [_refusals], changed nothing; an answer with a `ts` changed the
/// message it names; any other answer may have changed it.
final _readingRule = CreationReadingRule.of(
  refusingStatuses: [RefusingStatus.parse(429)!],
  okField: OkField(
    _field('ok'),
    reason: ReasonField(_field('error'), refusedWhen: _refusals),
  ),
  createdAt: _field('ts'),
)!; // three different top-level fields, which one set of kept fields holds

JsonPath _field(String name) => JsonPath([JsonKey(JsonFieldName.parse(name)!)]);

/// The errors https://docs.slack.dev/reference/methods/chat.update lists that
/// mean Slack changed nothing. Left out, so read as maybe changed: the errors
/// that may follow part of the work (`internal_error`, `fatal_error`,
/// `update_failed`), a service or request that failed partway
/// (`service_unavailable`, `request_timeout`), and those about files,
/// attachments, metadata or broadcasting, which a change here never asks for.
final _refusals = {
  for (final error in const [
    'access_denied',
    'accesslimited',
    'account_inactive',
    'as_user_not_supported',
    'block_mismatch',
    'cant_update_message',
    'channel_not_found',
    'deprecated_endpoint',
    'edit_window_closed',
    'ekm_access_denied',
    'enterprise_is_restricted',
    'external_channel_migrating',
    'invalid_arg_name',
    'invalid_arguments',
    'invalid_array_arg',
    'invalid_auth',
    'invalid_blocks',
    'invalid_blocks_format',
    'invalid_channel_id',
    'invalid_charset',
    'invalid_form_data',
    'invalid_post_type',
    'is_inactive',
    'markdown_text_conflict',
    'message_limit_exceeded',
    'message_not_found',
    'method_deprecated',
    'missing_argument',
    'missing_post_type',
    'missing_scope',
    'msg_too_long',
    'no_permission',
    'no_text',
    'not_allowed_token_type',
    'not_authed',
    'org_login_required',
    'posting_to_channel_denied',
    'ratelimited',
    'streaming_state_conflict',
    'team_access_not_granted',
    'team_added_to_org',
    'team_not_found',
    'token_expired',
    'token_revoked',
    'two_factor_setup_required',
  ])
    SiteReason.parse(error)!,
};
