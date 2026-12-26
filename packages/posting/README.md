# is_slack_posting

How the agent's posts reach people in Slack, described and never sent:

- `drawSlackPost` draws a granted post as the bodies of `chat.postMessage`
  requests, escaped so they ping no one, for the flight director to check
  against Slack's post shape (`is_slack_vocabulary`'s `SlackPostShape`)
  and a web driver to sign and send. A post it can't draw, such as one
  over 10 messages, it refuses.

It holds no Slack token. It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
