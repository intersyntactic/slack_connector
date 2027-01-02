# is_slack_vocabulary

What Slack's relay and posting must agree on:

- Slack's ids: `SlackChannelId`, `SlackTs`, `SlackUserId` and the rest.
- `SlackIdSegment`: a Slack id escaped into one segment of an
  intersyntactic address or id.
- `SlackActorId`: how a Slack person is named.
- `slackPostEndpoint`: where a post to a Slack conversation goes, pinning
  `channel` (`slackChannelPin`), and `thread_ts` (`slackThreadPin`) outside
  a DM.
- `SlackPostShape`: Slack's four post shapes, the data Nick signs off and
  the flight director writes every post from: a thread's or a DM's, with
  link previews off or on. Each has one place, for text, allows at most
  `slackMaxMessagesPerPost` (10) messages, and reads Slack's answer by one
  rule. The shape doesn't hold the text to a length or escape it:
  `is_slack_posting` does both, and cuts at `slackMaxTextLength` (4,000 code
  units).
- `SlackNoticeShape`: the two shapes of a notice that something was refused:
  the flight director's sentence in small grey text, which no post can have.
- `slackShapes`: every shape above, by a name that stays the same. A test
  holds that none of them makes a place of a field in
  `slackFieldsNeverAPlace`, the ones that route a message.
- `slackSourceMessageId`: the id a message there has.

It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
