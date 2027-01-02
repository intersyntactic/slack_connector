# is_slack_posting

How the agent's posts reach people in Slack, described and never sent:

- `drawSlackPost` gives the text of each message a post takes, escaped so it
  pings no one. The flight director writes the `chat.postMessage` requests
  from Slack's signed-off post shape (`is_slack_vocabulary`'s
  `SlackPostShape`) and a web driver sends them. A post it can't draw, such
  as one over 10 messages, it refuses. Nothing checks the text after this.

- `slack-post-drawing` is the program that answers the flight director's Slack
  drawing requests in the logbook with it, through the loop every connector
  shares, [is_post_drawing_loop](https://github.com/intersyntactic/post_drawing_loop).
  Approval cards and notices are filled in by the flight director and never
  reach it.

## Running it

```
LOGBOOK_READ_SOCKET=<absolute path> LOGBOOK_WRITE_SOCKET=<absolute path> \
  slack-post-drawing
```

Build it with `dart compile exe packages/posting/bin/slack_post_drawing.dart`.
It takes no arguments and logs to stderr, never a post's text.

| Exit code | Why | Then |
|---|---|---|
| 78 | A socket isn't set to an absolute path, or the sender table refuses it | Fix the setup |
| 1 | The logbook went away, or an answer may or may not be in | Start it again |
| 64 | It was given an argument | Fix the command |

A drawing that takes over 5 seconds is stopped and answered as a refusal, so
one post can't hold up the rest.

A socket path that is absolute but wrong gives 1 at every start, so watch for
a program that keeps restarting. The sender table needs:

```
<this user> answer-to-drawing-request.slack
extends: drawing-request.slack -
extends: answer-to-drawing-request.slack drawing-request.slack
reads: <this user> drawing-request.slack answer-to-drawing-request.slack
```

It holds no Slack token. It is part of
[slack_connector](https://github.com/intersyntactic/slack_connector), whose
README describes the whole connector.
