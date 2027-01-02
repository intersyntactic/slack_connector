# Slack's connector

Slack for intersyntactic. A message in Slack can start or join a conversation
with an agent, and the agent's posts go back to the thread they belong to. A
reaction is recorded, but means nothing to the agent yet.

A connector knows one outside platform and is named for it alone. In Slack
people talk and the agent posts, so this connector's relay plugs into is_relay
on the way in, and its posting half into the flight director on the way out.
It sends nothing itself.

## How a message travels

```
Slack ──▶ slack-relay ──▶ logbook ──▶ docking station ──▶ trajectory ──▶ flight director ──▶ Slack
          (is_slack_relay: (keeps      (reads what the                    (grants the post;
           checks and      each        translator said)                   is_slack_posting
           translates)     delivery)                                      draws it)
```

## The packages

This repo is a pub workspace: the root `pubspec.yaml` lists the members, and
they resolve together into one `pubspec.lock`, so the relay and posting always
share one version of the vocabulary.

| Package | Folder | Holds |
|---|---|---|
| `is_slack_relay` | `packages/relay` | The `slack-relay` program, the public entry point for Slack's deliveries: each one's signature and workspace checked, its bytes parsed, and `SlackEventTranslator` saying what it is. [Its README](packages/relay/README.md) says how to run it and set up the Slack app. |
| `is_slack_posting` | `packages/posting` | `drawSlackPost`: the text of each message a post takes, escaped so it pings no one, or a refusal when it would take more than 10. The flight director writes the messages from `is_slack_vocabulary`'s `SlackPostShape`. Its program, `slack-post-drawing`, answers the flight director's requests in the logbook. [Its README](packages/posting/README.md) says how to run it. |
| `is_slack_vocabulary` | `packages/vocabulary` | What the other two must agree on: Slack's ids, how one becomes part of an intersyntactic address or id, how a Slack person is named, where a post goes, and the shapes, signed off as data, a post may take. |

Credentials live with the flight director's drivers, not here.

## Checking it

```
dart pub get
dart analyze --fatal-infos
(cd packages/relay && dart test)
(cd packages/posting && dart test)
(cd packages/vocabulary && dart test)
```

Each package is tagged `<package>-v<version>`, such as `is_slack_relay-v0.22.0`.
