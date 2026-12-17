# is_slack_vocabulary

What Slack's relay and posting must agree on:

- Slack's ids: `SlackChannelId`, `SlackTs`, `SlackUserId` and the rest.
- `SlackIdSegment`: a Slack id escaped into one segment of an
  intersyntactic address or id.
- `SlackActorId`: how a Slack person is named.
- `slackPostEndpoint`: where a post to a Slack conversation goes.
- `slackSourceMessageId`: the id a message there has.

It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
