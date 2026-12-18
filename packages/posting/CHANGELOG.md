# Changelog

Each version is tagged `is_slack_posting-vX.Y.Z`, annotated, on main.

## 0.2.1

- **A post that would take more than `SlackPostRequests.maxMessages` (10)
  messages is refused.** `draw` returns `[]` for it, so the flight
  director denies it as one that does not fit, before anything is sent,
  and the agent learns it didn't fit. Each message is a `chat.postMessage`
  the flight director grants on its own, so a runaway post drew one per
  4,000 characters, and a refusal partway through left dozens sent.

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
