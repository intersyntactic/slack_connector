import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show SourceMessageId;

import 'slack_id_segment.dart';
import 'slack_ids.dart' show SlackChannelId, SlackTs;

/// The id the trajectory knows the Slack message at [ts] in [channel] by,
/// `<channel>|<ts>`. The only place the form is written, so whatever names a
/// Slack message names it alike. Each part is a [SlackIdSegment], with no
/// `|` or whitespace, so no two messages share an id. Null when the id is
/// too long to be a [SourceMessageId].
SourceMessageId? slackSourceMessageId(SlackChannelId channel, SlackTs ts) =>
    SourceMessageId.parse(
      '${SlackIdSegment.ofChannel(channel)}|${SlackIdSegment.ofTs(ts)}',
    );
