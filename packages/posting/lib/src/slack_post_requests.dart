import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        PostContent,
        PostText,
        PostsWithPinnedBodyFields,
        WritesPinnedBodyPostRequests;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show Origin, WebPath;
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

/// The text of each `chat.postMessage` that makes one post in a Slack
/// conversation, and how Slack's answers are read. Pure: no token, no
/// sending.
///
/// The text is escaped, so `<!channel>` or `<@U…>` in a post is shown as
/// written and never pings anyone. A post longer than [piece] is split
/// into several messages, at a line break where there is one, then a
/// space, and never inside an escape or a character. The footer ends the
/// last message, or is a message of its own when it won't fit there. A
/// post that would take more than [maxMessages] messages is not drawn.
final class SlackPostRequests implements WritesPinnedBodyPostRequests {
  const SlackPostRequests();

  /// The most UTF-16 code units one message carries: Slack's advice for a
  /// message's text, which it truncates far above this.
  static const piece = 4000;

  @override
  Set<({Origin origin, WebPath path})> get addresses => {
    (origin: slackWebApiOrigin, path: slackPostMessagePath),
  };

  /// The text of each message that posts [content] in [to]'s conversation,
  /// in order. The flight director puts each in a body with [to]'s pinned fields
  /// and nothing else. Each is [content]'s text escaped (`&`, `<`, `>`), so
  /// it differs from the decided text where the decided text would have
  /// mentioned someone or the channel: escaping only takes that power away.
  /// A piece that [PostText.parse] calls blank (whitespace or format
  /// characters such as U+200B only) is not sent, so the only other text
  /// lost is text nobody can see.
  ///
  /// [] when the post would take more than [maxMessages] messages, so the
  /// flight director denies it as one that does not fit, before anything
  /// is sent.
  @override
  List<PostText> draw(
    PostsWithPinnedBodyFields to,
    TrajectoryId trajectory,
    PostContent content,
  ) {
    final pieces = _split(_escaped(content.text.value));
    if (content.footer case final footer?) {
      final last = '${pieces.last}\n\n${_escaped(footer.value)}';
      if (last.length <= piece) {
        pieces.last = last;
      } else {
        pieces.addAll(_split(_escaped(footer.value)));
      }
    }
    if (pieces.length > maxMessages) return const [];
    // _split keeps no blank piece and a footer only adds text, so none drops.
    return [for (final text in pieces) ?PostText.parse(text)];
  }

  /// The most messages one post goes out as. Each is a `chat.postMessage`
  /// the flight director grants separately, and Slack may refuse one
  /// partway through, so a runaway post must not become hundreds.
  static const maxMessages = 10;

  /// Slack's 429, and its `"ok": false` with one of [_refusals], posted
  /// nothing; an answer with a `ts` posted the message it names; any other
  /// answer may have posted.
  @override
  CreationReadingRule get readingRule => _readingRule;

  // Three different top-level fields, which one set of kept fields can hold.
  static final _readingRule = CreationReadingRule.of(
    refusingStatuses: [RefusingStatus.parse(429)!],
    okField: OkField(
      _field('ok'),
      reason: ReasonField(_field('error'), refusedWhen: _refusals),
    ),
    createdAt: _field('ts'),
  )!;

  static JsonPath _field(String name) =>
      JsonPath([JsonKey(JsonFieldName.parse(name)!)]);

  /// [text] with Slack's three control characters escaped, as Slack asks.
  static String _escaped(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  /// [text] in pieces of at most [piece] code units, none of them blank as
  /// [PostText.parse] means it.
  static List<String> _split(String text) {
    final pieces = <String>[];
    // An index into [text], so no piece copies all the text after it.
    var start = 0;
    while (text.length - start > piece) {
      final head = text.substring(start, start + piece);
      final cut = _cutIn(head);
      pieces.add(head.substring(0, cut));
      start += cut;
      if (text.startsWith('\n', start)) start += 1;
    }
    pieces.add(text.substring(start));
    return [
      for (final p in pieces)
        if (PostText.parse(p) != null) p,
    ];
  }

  /// Where to end a piece that starts as [head], [piece] code units with
  /// more text after them.
  static int _cutIn(String head) {
    var cut = head.lastIndexOf('\n');
    if (cut < piece ~/ 2) cut = head.lastIndexOf(' ');
    if (cut < piece ~/ 2) cut = piece;
    // Not inside an escape such as `&amp;`.
    final amp = head.lastIndexOf('&', cut - 1);
    if (amp >= 0 && amp > cut - 5 && !head.substring(amp, cut).contains(';')) {
      cut = amp;
    }
    // Not between the two halves of a surrogate pair.
    final before = head.codeUnitAt(cut - 1);
    if (before >= 0xD800 && before <= 0xDBFF) cut -= 1;
    return cut;
  }
}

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
