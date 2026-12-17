# is_slack_posting

How the agent's posts reach people in Slack, described and never sent:

- `SlackPostRequests` splits a post into the text of each
  `chat.postMessage`, escaped so it pings no one, for the flight director to
  grant and a web driver to sign and send. Its `readingRule` says which of
  Slack's answers mean the message was posted.
- The program `slack-post-drawing` prints those texts for a post read from
  stdin.

It holds no Slack token. It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
