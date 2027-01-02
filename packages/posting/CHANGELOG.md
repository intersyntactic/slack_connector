# Changelog

Each version is tagged `is_slack_posting-vX.Y.Z`, annotated, on main.

## 0.3.0

- Requires is_conversation_vocabulary ^0.17.0, is_web_request_vocabulary
  ^0.15.0 and is_slack_vocabulary ^0.3.0.
- **`drawSlackPost`** replaces `SlackPostRequests`. It answers a request to
  draw a post with a `DrawnPost`: the text of each message, in
  `slackTextPlace`, and never where a message goes. Or it answers a
  `RefusedToDraw`: `UnknownShape` for a shape that isn't one of
  `SlackPostShape`'s for the endpoint's pins, `TooManyMessages` for a post
  that would take more than 10. The reading rule moved into the shape.
- The footer is a message of its own, and a `\r\n` or lone `\r` is sent as
  `\n`.
- **`slack-post-drawing` is now the program a service runs**: it answers the
  flight director's Slack drawing requests in the logbook, with
  is_post_drawing_loop. It takes no arguments and prints no requests.
- Requires is_node_vocabulary ^0.1.1, is_post_drawing_loop ^0.1.0 and Dart
  3.14.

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
