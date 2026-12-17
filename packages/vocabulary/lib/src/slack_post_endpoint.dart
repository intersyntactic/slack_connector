import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        BodyFieldName,
        PinnedBodyFields,
        PostsWithPinnedBodyFields,
        SourceMessageId;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show Origin, WebPath;

import 'slack_ids.dart' show SlackChannelId, SlackTs;

import 'slack_id_segment.dart';

/// Where every post to Slack is sent: one site for every workspace, since the
/// account's token names the workspace.
final slackWebApiOrigin = Origin.parse('https://slack.com')!;

/// The one path every post to Slack is sent to.
final slackPostMessagePath = WebPath.parse('/api/chat.postMessage')!;

/// The id the trajectory knows the Slack message at [ts] in [channel] by,
/// `<channel>|<ts>`. The only place the form is written, so whatever names a
/// Slack message names it alike. Each part is a [SlackIdSegment], with no
/// `|` or whitespace, so no two messages share an id. Null when the id is
/// too long to be a [SourceMessageId].
SourceMessageId? slackSourceMessageId(SlackChannelId channel, SlackTs ts) =>
    SourceMessageId.parse(
      '${SlackIdSegment.ofChannel(channel)}|${SlackIdSegment.ofTs(ts)}',
    );

/// `chat.postMessage`'s field naming the conversation.
final slackChannelField = BodyFieldName.parse('channel')!;

/// `chat.postMessage`'s field naming the thread.
final slackThreadField = BodyFieldName.parse('thread_ts')!;

/// `chat.postMessage`'s field holding the message's text.
final slackTextField = BodyFieldName.parse('text')!;

/// Where a post in [channel] goes, in [thread] when there is one:
/// `chat.postMessage` with `channel`, and `thread_ts` for a thread, pinned,
/// and the text in `text`. The flight director sends those fields and
/// nothing else, so no post carries a field that would reach past the pin or
/// the text's escaping, such as `reply_broadcast`, `blocks`, `link_names` or
/// `username`, nor, for a post with no thread, a `thread_ts` that would put
/// it in someone else's.
PostsWithPinnedBodyFields slackPostEndpoint(
  SlackChannelId channel, {
  SlackTs? thread,
}) => PostsWithPinnedBodyFields.at(
  origin: slackWebApiOrigin,
  path: slackPostMessagePath,
  // Two fixed field names, neither the text field, so pinning takes them.
  pinned: PinnedBodyFields.pinning({
    slackChannelField: '$channel',
    slackThreadField: ?thread?.toString(),
  }, textField: slackTextField)!,
)!;
