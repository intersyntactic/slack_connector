/// The agent's posts to Slack: [drawSlackPost] draws a granted post as the
/// bodies of `chat.postMessage` requests, escaped so they ping no one, or
/// refuses one it can't draw. It sends nothing and holds no token.
library;

export 'src/slack_post_drawing.dart';
