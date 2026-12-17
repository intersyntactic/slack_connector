/// The agent's posts to Slack: [SlackReplyRequests] splits a granted post into
/// the text of each `chat.postMessage` request, escaped so it pings no one,
/// and reads back what each one posted.
library;

export 'src/slack_reply_requests.dart';
