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
  the flight director checks every post against: a thread's or a DM's,
  with link previews off or on. Each allows at most
  `slackMaxMessagesPerPost` (10) messages of `slackMaxTextLength` (4,000)
  code units of escaped text, and reads Slack's answer by one rule.
- `SlackApprovalCardShape`: the shapes of an approval card, in a thread or a
  DM, also signed off as data, and `SlackCardButton`, what its Approve and
  Refuse are called in a press. Beside each space, digit and punctuation
  character of the account and the action the shape puts an invisible
  left-to-right mark. It keeps Slack from showing `<!date^…>`, `:emoji:` or
  `&lt;` as something else, and keeps Arabic and Hebrew words in the order
  they are in, which a reader of either will find runs the wrong way for a
  sentence. Text copied off a card holds those marks too. A text's first
  line must start with a left-to-right character of its own, and an emoji,
  a rare symbol or a rare digit can still show out of place beside Arabic or
  Hebrew words.
- `slackSourceMessageId`: the id a message there has.

It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
