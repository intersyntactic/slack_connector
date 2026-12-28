# Changelog

Each version is tagged `is_slack_posting-vX.Y.Z`, annotated, on main.

## 0.3.0

- **`drawSlackPost` draws approval cards**: it takes an `ApprovedText`, and
  draws an `ApprovalCardContent` under a `SlackApprovalCardShape` as one
  message, or refuses it `tooLong` when a text doesn't fit its slot whole.
- Requires is_conversation_vocabulary ^0.17.0, is_web_request_vocabulary
  ^0.15.0 and is_slack_vocabulary ^0.3.0.
- **`drawSlackPost`** replaces `SlackPostRequests`. It answers a request
  to draw a post with a `DrawnPost`, each body `drawFromShape`'s for one piece, or
  a `RefusedToDraw`: `unknownShape` for a shape that isn't one of
  `SlackPostShape`'s for the endpoint's pins, `tooLong` for a post that
  would take more than 10 messages. The reading rule moved into the shape.
- **Pieces are cut from `textSlotSources(…, TextSource.post)`**, the strings the flight
  director checks each text slot against. With no footer join in the
  shape, as in all four of Slack's, the footer is a message of its own.
- A `\r\n` or lone `\r` is sent as `\n`, as the flight director reads the
  approved text.
- The `slack-post-drawing` program is gone; the drawing program that takes
  allowed posts from the logbook comes with the flight director's entry
  kinds for it.

## 0.2.0

- Requires is_conversation_vocabulary ^0.14.0, is_web_request_vocabulary
  ^0.13.0 and is_slack_vocabulary ^0.2.0. The grants posting is read
  through name an `asAccount`, where they named an `asSignIn`. No code here
  changed.

## 0.1.0

- `SlackPostRequests`, the text of the `chat.postMessage` requests that make
  a post and the rule Slack's answers are read by, and the program
  `slack-post-drawing`.
- Requires `is_web_request_vocabulary` ^0.12.1 and `checked_json` ^0.7.6, so
  nothing builds posting on a version that JSON keys chosen to collide can
  stall.
