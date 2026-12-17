/// The agent's posts to Slack: [SlackPostRequests] splits a granted post into
/// the text of each `chat.postMessage` request, escaped so it pings no one,
/// and gives the rule Slack's answers are read by.
library;

export 'src/slack_post_requests.dart';
