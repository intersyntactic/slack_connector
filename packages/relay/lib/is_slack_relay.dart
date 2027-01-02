/// Slack's relay: the check an is_relay [RelayServer] runs on each delivery,
/// the pure parse of a delivery's bytes, and [SlackEventTranslator], which
/// says what each recorded delivery is. The Slack ids its events carry are
/// is_slack_vocabulary's; import that package for them.
library;

export 'src/slack_delivery.dart';
export 'src/slack_delivery_check.dart';
export 'src/slack_event.dart';
export 'src/slack_event_translator.dart';
export 'src/slack_interaction.dart';
export 'src/slack_projection.dart';
export 'src/slack_response_url.dart';
