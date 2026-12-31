import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnsweredCardShape,
        ApprovalCardShape,
        LiveTextShape,
        NoticeShape,
        OrdinaryPostShape,
        PinName,
        PlaceName,
        PlatformName,
        PostEndpoint,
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

import 'slack_ids.dart' show SlackChannelId, SlackTs;

/// Slack, as a platform is named in addresses, endpoints and shapes.
final slackPlatform = PlatformName.parse('slack')!;

/// The pin naming a post's conversation: `chat.postMessage`'s `channel`.
final slackChannelPin = PinName.parse('channel')!;

/// The pin naming a post's thread: `chat.postMessage`'s `thread_ts`.
final slackThreadPin = PinName.parse('thread_ts')!;

/// Where a post in [channel] goes, in [thread] when there is one. A post
/// with no thread pins no `thread_ts`, so it is granted only under a shape
/// that has none and can't land in someone else's thread.
PostEndpoint slackPostEndpoint(SlackChannelId channel, {SlackTs? thread}) =>
    PostEndpoint.of(slackPlatform, {
      slackChannelPin: '$channel',
      slackThreadPin: ?thread?.toString(),
    })!; // a Slack id is never empty and JSON carries it

/// The one place in a post that `is_slack_posting` fills: `chat.postMessage`'s
/// `text`, escaped.
final slackTextPlace = PlaceName.parse('text')!;

/// The driver that carries Slack's posts: it holds the bot token and sends
/// each `chat.postMessage`. Signed off with each shape.
const slackPostDriver = 'web-driver';

/// The most messages one post to Slack goes out as. Each is a
/// `chat.postMessage` sent on its own, and Slack may refuse one partway
/// through, so a runaway post is refused rather than sent as hundreds.
const slackMaxMessagesPerPost = 10;

/// The most UTF-16 code units of escaped text one message carries.
/// `chat.postMessage` truncates `text` past 40,000 characters and
/// recommends staying under 4,000.
const slackMaxTextLength = 4000;

/// Each of Slack's ordinary post shapes: a thread's or a DM's, with link
/// previews off or on. Its one place takes text, so a post can hold no block,
/// image or button. An agency signs the ones it allows, one for each set of pins;
/// the flight director picks the one whose pins are the conversation's.
enum SlackPostShape {
  /// A reply in a thread, with `unfurl_links` and `unfurl_media` false.
  thread(inThread: true, linkPreviews: false),

  /// A reply in a thread, with `unfurl_links` and `unfurl_media` true:
  /// Slack fetches the post's links and media to show previews.
  threadWithLinkPreviews(inThread: true, linkPreviews: true),

  /// A top-level message in a DM, with `unfurl_links` and `unfurl_media`
  /// false.
  directMessage(inThread: false, linkPreviews: false),

  /// A top-level message in a DM, with `unfurl_links` and `unfurl_media`
  /// true: Slack fetches the post's links and media to show previews.
  directMessageWithLinkPreviews(inThread: false, linkPreviews: true);

  const SlackPostShape({required this.inThread, required this.linkPreviews});

  /// Whether this shape pins `thread_ts`.
  final bool inThread;

  /// Whether Slack may fetch a post's links to show a preview: an
  /// agency's choice, since a fetched link can carry data out.
  final bool linkPreviews;

  /// This shape as JSON, the data Nick signs off.
  JsonObject get json => JsonObject.of({
    'platform': slackPlatform.value,
    'driver': slackPostDriver,
    'webRequests': slackChatPostMessageJson,
    'post': {
      'body': {
        'object': {
          'channel': {'pinned': slackChannelPin.value},
          if (inThread) 'thread_ts': {'pinned': slackThreadPin.value},
          'text': {
            'place': {
              'name': slackTextPlace.value,
              'takes': 'text',
              'mayBeLeftOut': false,
            },
          },
          'unfurl_links': {'fixed': linkPreviews},
          'unfurl_media': {'fixed': linkPreviews},
        },
      },
      'maxRequestsPerPost': slackMaxMessagesPerPost,
    },
  });

  /// This shape, read from [json] as the flight director reads it.
  OrdinaryPostShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values)
      switch (PostShape.fromJson(JsonValue.parse(s.json))) {
        final OrdinaryPostShape shape => shape,
        AnsweredCardShape() ||
        ApprovalCardShape() ||
        LiveTextShape() ||
        NoticeShape() => throw StateError('$s is not an ordinary post'),
      },
  ];

  /// The Slack shape [shape] is; null when it is none of them.
  static SlackPostShape? of(PostShape shape) {
    for (final s in values) {
      if (s.shape == shape) return s;
    }
    return null;
  }
}

/// A shape's `webRequests` for `chat.postMessage`: its address, and how its
/// answer is read. For this package's shapes alone.
final slackChatPostMessageJson = <String, Object?>{
  'address': {
    'base': {'literal': 'https://slack.com/api/'},
    'segments': [
      {'literal': 'chat.postMessage'},
    ],
  },
  'response': _readingRule.toJson(),
};

/// How Slack's answer to `chat.postMessage` is read: a 429, or `"ok":
/// false` with one of [_refusals], posted nothing; an answer with a `ts`
/// posted the message it names; any other answer may have posted.
final _readingRule = CreationReadingRule.of(
  refusingStatuses: [RefusingStatus.parse(429)!],
  okField: OkField(
    _field('ok'),
    reason: ReasonField(_field('error'), refusedWhen: _refusals),
  ),
  createdAt: _field('ts'),
)!; // three different top-level fields, which one set of kept fields holds

JsonPath _field(String name) => JsonPath([JsonKey(JsonFieldName.parse(name)!)]);

/// The errors https://docs.slack.dev/reference/methods/chat.postMessage
/// lists that mean Slack posted nothing. Left out, so read as maybe posted:
/// the errors it says may follow part of the work (`internal_error`,
/// `fatal_error`), a service or request that failed partway
/// (`service_unavailable`, `request_timeout`), and those about a duplicate or
/// a draft, which a post here never asks for.
final _refusals = {
  for (final error in const [
    'access_denied',
    'accesslimited',
    'account_inactive',
    'agent_prompt_display_not_allowed',
    'app_access_restricted',
    'as_user_not_supported',
    'attachment_payload_limit_exceeded',
    'cannot_reply_to_message',
    'channel_not_found',
    'deprecated_endpoint',
    'ekm_access_denied',
    'enterprise_is_restricted',
    'invalid_arg_name',
    'invalid_arguments',
    'invalid_array_arg',
    'invalid_auth',
    'invalid_blocks',
    'invalid_blocks_format',
    'invalid_charset',
    'invalid_form_data',
    'invalid_metadata_format',
    'invalid_metadata_schema',
    'invalid_post_type',
    'is_archived',
    'markdown_text_conflict',
    'message_limit_exceeded',
    'messages_tab_disabled',
    'metadata_must_be_sent_from_app',
    'metadata_too_large',
    'method_deprecated',
    'missing_argument',
    'missing_file_data',
    'missing_post_type',
    'missing_scope',
    'msg_blocks_too_long',
    'no_permission',
    'no_text',
    'not_allowed_token_type',
    'not_authed',
    'not_in_channel',
    'org_login_required',
    'posting_to_channel_denied',
    'rate_limited',
    'ratelimited',
    'restricted_action',
    'restricted_action_non_threadable_channel',
    'restricted_action_read_only_channel',
    'restricted_action_thread_locked',
    'restricted_action_thread_only_channel',
    'send_on_behalf_not_allowed',
    'slack_connect_canvas_sharing_blocked',
    'slack_connect_file_link_sharing_blocked',
    'slack_connect_lists_sharing_blocked',
    'team_access_not_granted',
    'team_added_to_org',
    'team_not_found',
    'token_expired',
    'token_revoked',
    'too_many_attachments',
    'too_many_contact_cards',
    'two_factor_setup_required',
  ])
    SiteReason.parse(error)!,
};
