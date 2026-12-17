/// What Slack's relay and posting must agree on.
///
/// - Slack's ids ([SlackChannelId], [SlackTs], [SlackUserId] and the rest).
/// - [SlackIdSegment]: a Slack id escaped into one segment of an
///   intersyntactic address or id.
/// - [SlackActorId]: how a Slack person is named.
/// - [slackPostEndpoint] and [slackSourceMessageId]: where a post to a Slack
///   conversation goes, and the id a message there has.
library;

export 'src/slack_actor_id.dart';
export 'src/slack_id_segment.dart';
export 'src/slack_ids.dart';
export 'src/slack_post_endpoint.dart';
