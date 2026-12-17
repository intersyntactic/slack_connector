/// A Slack adapter for intersyntactic.
///
/// - [SlackEventTranslator]: the docking station's translator for what the
///   Slack relay recorded, turning each delivery into a translated event.
/// - [slackReplyEndpoint] and [SlackReplyRequests]: where a reply goes and
///   how one is drawn as a `chat.postMessage` request for the airlock.
/// - [SlackActorId]: how a Slack person is named.
///
/// The relay's library, `is_slack_relay.dart`, which checks and parses Slack's
/// deliveries, is exported too, so a consumer needs only this import.
library;

export 'is_slack_relay.dart';

export 'src/slack_actor_id.dart';
export 'src/slack_event_translator.dart';
export 'src/slack_reply_endpoint.dart';
export 'src/slack_reply_requests.dart';
