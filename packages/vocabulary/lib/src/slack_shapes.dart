import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostShape;

import 'slack_answered_card_shape.dart';
import 'slack_approval_card_shape.dart';
import 'slack_notice_shape.dart';
import 'slack_post_shape.dart';

/// Every shape this package gives for signing off, by a name that stays the
/// same while the shape changes, so a test of a rules file can say which one
/// the file holds.
final slackShapes = Map<String, PostShape>.unmodifiable({
  'thread-post': SlackPostShape.thread.shape,
  'thread-post-with-link-previews': SlackPostShape.threadWithLinkPreviews.shape,
  'direct-message-post': SlackPostShape.directMessage.shape,
  'direct-message-post-with-link-previews':
      SlackPostShape.directMessageWithLinkPreviews.shape,
  'thread-approval-card': SlackApprovalCardShape.thread.shape,
  'direct-message-approval-card': SlackApprovalCardShape.directMessage.shape,
  'thread-answered-card': SlackAnsweredCardShape.thread.shape,
  'direct-message-answered-card': SlackAnsweredCardShape.directMessage.shape,
  'thread-notice': SlackNoticeShape.thread.shape,
  'direct-message-notice': SlackNoticeShape.directMessage.shape,
});

/// Every field of `chat.postMessage` or `chat.update` that says where a
/// message goes, which one changes, who sees it or is notified, who it is
/// from, what kind of message it is, or what Slack fetches for it, in lower
/// case. A shape may fix or pin one, or leave it out, and never makes a place
/// of it, or of anything inside it.
///
/// From https://docs.slack.dev/reference/methods/chat.postMessage and
/// https://docs.slack.dev/reference/methods/chat.update: every argument they
/// list but `text`, `markdown_text` and `mrkdwn`, which are what a message
/// says.
const slackFieldsNeverAPlace = {
  'as_user',
  'attachments',
  'blocks',
  'channel',
  'current_draft_last_updated_ts',
  'file_ids',
  'icon_emoji',
  'icon_url',
  'link_names',
  'metadata',
  'parse',
  'reply_broadcast',
  'thread_ts',
  'token',
  'ts',
  'unfurl_app_links',
  'unfurl_links',
  'unfurl_media',
  'unfurled_attachments',
  'username',
};
