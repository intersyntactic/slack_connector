# Changelog

Each version is tagged `is_slack_vocabulary-vX.Y.Z`, annotated, on main.

## 0.3.0

- **`SlackApprovalCardShape`**: the shapes of an approval card, in a thread
  or a DM, which the flight director fills in: each field of its account and
  of the action, a label and a value, then the agent's reason, and an Approve
  and a Refuse button, `SlackCardButton`. A long value goes over several
  blocks. At most `slackCardMostBlocks` (49) blocks and `slackCardMostBytes`
  (12,000) bytes. The buttons' `block_id` names the card's thread, since a
  press brings it back.
- **`SlackAnsweredCardShape`**: the shapes a card changes to once it is
  answered or times out, sent to `chat.update`: the card's own blocks, and how
  it ended, under a heading and in a box, where the buttons were. `SlackApprovalCardShape.answered`
  is the one for each card.
- Requires is_conversation_vocabulary ^0.17.0 and is_web_request_vocabulary
  ^0.15.0: a post is written from a post shape, data Nick signs off.
- **Each shape names its driver, `slackPostDriver` (`web-driver`)**, the
  web request driver that holds the bot token. Its address and reading rule
  sit under `webRequests`.
- **`SlackPostShape`**: Slack's four shapes, a thread's and a DM's, each
  with link previews off (`unfurl_links` and `unfurl_media` false) or on.
  `json` is the data that is signed off; `shape` is it read back; `of`
  names the one a `PostShape` is. Each allows at most
  `slackMaxMessagesPerPost` (10) messages, and reads Slack's answer by the
  rule `is_slack_posting` used to give. It doesn't escape or measure the
  text: `is_slack_posting` does, to `slackMaxTextLength` (4,000) code units. A connector fills one place,
  `slackTextPlace`, with text and nothing else.
- **`SlackNoticeShape`**: the shapes of a notice that something was refused,
  in a thread or a DM: the flight director's sentence in small grey text.
- **`slackShapes`**, every shape by a name that stays the same, and
  **`slackFieldsNeverAPlace`**, the fields that route a message.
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
