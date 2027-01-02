/// The agent's posts to Slack: [drawSlackPost] gives the text of each
/// message a post takes, escaped so it pings no one, or refuses one it can't
/// draw. It never says where a message goes. It sends nothing and holds no token.
/// The `slack-post-drawing` program answers the flight director with it.
library;

export 'src/slack_post_drawing.dart';
