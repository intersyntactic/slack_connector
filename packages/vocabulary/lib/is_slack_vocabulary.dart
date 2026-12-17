/// What Slack's relay and posting must agree on.
///
/// - Slack's ids ([SlackChannelId], [SlackTs], [SlackUserId] and the rest).
/// - [SlackIdSegment]: a Slack id escaped into one segment of an
///   intersyntactic address or id.
/// - [SlackActorId]: how a Slack person is named.
/// - [slackReplyEndpoint] and [slackSourceMessageId]: where a post to a Slack
///   conversation goes, and the id a message there has. The relay names a
///   reaction's target with the id posting records for the message, so both
///   take it from here.
library;

export 'src/slack_actor_id.dart';
export 'src/slack_id_segment.dart';
export 'src/slack_ids.dart';
export 'src/slack_reply_endpoint.dart';
