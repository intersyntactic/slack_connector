# Slack's conversation connector

Slack for intersyntactic. A message in Slack can start or join a conversation
with an agent, a ✅ or ❌ on the agent's message is a verdict, and the agent's
posts go back to the thread they belong to.

A connector knows one outside service. A conversation connector is one where
people talk and the agent posts: it plugs into is_relay on the way in and into
the flight director on the way out, and sends nothing itself.

## How a message travels

```
Slack ──▶ slack-relay ──▶ logbook ──▶ docking station ──▶ trajectory ──▶ flight director ──▶ Slack
          (is_slack_relay: (records    (reads what the                    (grants the post;
           checks, records every       translator said)                   is_slack_posting
           and translates) delivery)                                      draws it)
```

## The packages

This repo is a pub workspace: the root `pubspec.yaml` lists the members, and
they resolve together into one `pubspec.lock`, so the relay and posting always
share one version of the vocabulary.

| Package | Folder | Holds |
|---|---|---|
| `is_slack_relay` | `packages/relay` | The `slack-relay` program, the public entry point for Slack's deliveries: each one's signature and workspace checked, its bytes parsed, and `SlackEventTranslator` saying what it is. [Its README](packages/relay/README.md) says how to run it and set up the Slack app. |
| `is_slack_posting` | `packages/posting` | `SlackReplyRequests`, also run as the `slack-reply-drawing` program: a granted post split into the text of each `chat.postMessage`, escaped so it pings no one, and what each one posted read back. |
| `is_slack_vocabulary` | `packages/vocabulary` | What the other two must agree on: Slack's ids, how one becomes part of an intersyntactic address or id, how a Slack person is named, and where a post goes. The id a reaction's target is named by is the id a post is recorded under, because both come from here. |

Credentials live with the flight director's drivers, not here.

## Checking it

```
dart pub get
dart analyze --fatal-infos
(cd packages/relay && dart test)
(cd packages/posting && dart test)
```

Each package is tagged `<package>-v<version>`, such as `is_slack_relay-v0.22.0`.
