# is_slack_posting

How the agent's posts reach people in Slack, described and never sent:

- `drawSlackPost` gives the text of each message a post takes, escaped so it
  pings no one. The flight director writes the `chat.postMessage` requests
  from Slack's signed-off post shape (`is_slack_vocabulary`'s
  `SlackPostShape`) and a web driver sends them. A post it can't draw, such
  as one over 10 messages, it refuses. Nothing checks the text after this.

It holds no Slack token. It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
