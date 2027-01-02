/// What Slack's relay and posting must agree on.
///
/// - Slack's ids ([SlackChannelId], [SlackTs], [SlackUserId] and the rest).
/// - [SlackIdSegment]: a Slack id escaped into one segment of an
///   intersyntactic address or id.
/// - [SlackActorId]: how a Slack person is named.
/// - [slackPostEndpoint] and [SlackPostShape]: where a post to a Slack
///   conversation goes, and the shapes, signed off as data, it may take.
/// - [SlackApprovalCardShape] and [SlackCardButton]: the shapes of an approval
///   card, and the buttons a press on one names.
/// - [SlackAnsweredCardShape]: the shapes that card changes to once it is
///   answered or times out.
/// - [SlackNoticeShape]: the shapes of a notice that something was refused.
/// - [slackShapes]: every shape, by name, and [slackFieldsNeverAPlace], the
///   fields none of them may leave to a connector.
/// - [slackSourceMessageId]: the id a message in Slack has.
library;

export 'src/slack_actor_id.dart';
export 'src/slack_answered_card_shape.dart';
export 'src/slack_approval_card_shape.dart';
export 'src/slack_card_words.dart'
    show
        slackCardBlockMaxLength,
        slackCardHeadings,
        slackCardMostBlocks,
        slackCardMostBytes,
        slackCardWhyMaxLength,
        slackCardWrapEvery;
export 'src/slack_id_segment.dart';
export 'src/slack_ids.dart';
export 'src/slack_notice_shape.dart';
export 'src/slack_post_shape.dart' hide slackChatPostMessageJson;
export 'src/slack_shapes.dart';
export 'src/slack_source_message_id.dart';
