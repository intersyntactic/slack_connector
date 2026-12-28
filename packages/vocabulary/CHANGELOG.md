# Changelog

Each version is tagged `is_slack_vocabulary-vX.Y.Z`, annotated, on main.

## 0.3.0

- **`SlackApprovalCardShape`**: the shapes of an approval card, in a thread
  or a DM: the flight director's account, the action and the agent's reason,
  each whole and under a fixed heading, with an Approve and a Refuse button,
  `SlackCardButton`. An invisible mark sits beside each space, digit and
  punctuation character of the account and the action, so that they show as
  written and in order; text copied off a card holds those marks too. The buttons'
  `block_id` names the card's thread, since a press brings it back.
- Requires is_conversation_vocabulary ^0.17.0 and is_web_request_vocabulary
  ^0.15.0: a post is checked against
  a post shape, data Nick signs off.
- **Each shape names its driver, `slackPostDriver` (`web-driver`)**, the
  web request driver that holds the bot token. Its address and reading rule
  sit under `webRequests`, and its text slot reads `source: post`, as
  is_conversation_vocabulary 0.17.0 requires.
- **`SlackPostShape`**: Slack's four shapes, a thread's and a DM's, each
  with link previews off (`unfurl_links` and `unfurl_media` false) or on.
  `json` is the data that is signed off; `shape` is it read back; `of`
  names the one a `PostShape` is. Each allows at most
  `slackMaxMessagesPerPost` (10) messages of at most
  `slackMaxTextLength` (4,000) code units, and reads Slack's answer by the
  rule `is_slack_posting` used to give.
- `slackPlatform`: Slack's `PlatformName`, which core no longer names.
- `slackPostEndpoint` returns a `PostEndpoint` pinning `channel`, and
  `thread_ts` for a thread (`slackChannelPin`, `slackThreadPin`).
  `slackWebApiOrigin`, `slackPostMessagePath` and the three
  `BodyFieldName`s are gone: the shape holds the address and fields.

## 0.2.0

- Requires is_conversation_vocabulary ^0.14.0, whose
  `PostsWithPinnedBodyFields` `slackPostEndpoint` returns.

## 0.1.0

- Slack's ids, how one becomes part of an intersyntactic address or id, how
  a Slack person is named, and where a post to a Slack conversation goes.
