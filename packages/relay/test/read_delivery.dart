import 'dart:typed_data';

import 'package:is_slack_relay/is_slack_relay.dart';

/// The event or command in Slack's [bytes]; null for anything else.
SlackEvent? slackEventIn(Uint8List bytes) => switch (readSlackDelivery(bytes)) {
  SlackDeliveredEvent(:final event) => event,
  SlackDeliveredInteraction() ||
  SlackHandshake() ||
  SlackNotCovered() ||
  SlackMalformed() => null,
};

/// The interaction in Slack's [bytes]; null for anything else.
SlackInteraction? slackInteractionIn(Uint8List bytes) =>
    switch (readSlackDelivery(bytes)) {
      SlackDeliveredInteraction(:final interaction) => interaction,
      SlackDeliveredEvent() ||
      SlackHandshake() ||
      SlackNotCovered() ||
      SlackMalformed() => null,
    };
