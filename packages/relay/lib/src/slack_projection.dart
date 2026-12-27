/// What the Slack relay records of a delivery: a closed projection, never
/// Slack's bytes. A card press brings back the secret that approves, in the
/// button's `value` and maybe again in a copy of the card, and a command
/// brings a `response_url` that posts, so each field recorded is one the
/// translator reads, and typed.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ApprovalCardSecretSha256;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';

import 'slack_event.dart';
import 'slack_interaction.dart';

/// What the relay makes of one authentic delivery.
sealed class SlackProjecting {
  const SlackProjecting();
}

/// [projection] is what to record of it.
final class SlackProjected extends SlackProjecting {
  const SlackProjected(this.projection);
  final SlackProjection projection;
}

/// A press on an approval card's button that can't be read as one, such as
/// one with no well-formed secret. [reason] is for a log and names no value.
final class SlackCardPressUnusable extends SlackProjecting {
  const SlackCardPressUnusable(this.reason);
  final String reason;
}

/// [event] as the relay records it.
SlackProjecting projectSlackEvent(SlackEvent event) =>
    SlackProjected(switch (event) {
      SlackMessage(mention: false) => SlackProjectedMessage(event),
      // Every mention also arrives as a message.
      SlackMessage() ||
      SlackMessageEdited() ||
      SlackMessageDeleted() ||
      SlackReactionAdded() ||
      SlackReactionRemoved() ||
      SlackCommand() => const SlackNothingRead(),
    });

/// [interaction] as the relay records it: a press on an approval card's
/// button, or nothing.
SlackProjecting projectSlackInteraction(SlackInteraction interaction) {
  switch (interaction) {
    case SlackMessageShortcut():
      return const SlackProjected(SlackNothingRead());
    case SlackBlockActions(
      :final actions,
      :final channel,
      :final containerMessageTs,
    ):
      if (!actions.any((a) => SlackCardButton.of(a.actionId) != null)) {
        return const SlackProjected(SlackNothingRead());
      }
      final [action, ...more] = actions; // one of them is a card's button
      if (more.isNotEmpty) {
        return const SlackCardPressUnusable('a card press with other actions');
      }
      if (action is! SlackButtonClicked) {
        return const SlackCardPressUnusable('a card action that is no button');
      }
      final secretSha256 = action.cardSecretSha256;
      if (secretSha256 == null) {
        return const SlackCardPressUnusable(
          'a card press with no well-formed secret',
        );
      }
      final inDm = '${action.blockId}' == slackCardBlockIdInDm;
      final thread = inDm ? null : _threadIn(action.blockId);
      if (!inDm && thread == null) {
        // Refused, so the presser sees it failed: at the wrong address it
        // would count for nothing.
        return const SlackCardPressUnusable(
          'a card press whose block_id names no thread',
        );
      }
      final actionTs = action.actionTs;
      if (channel == null || containerMessageTs == null || actionTs == null) {
        return const SlackCardPressUnusable(
          'a card press missing its channel, message ts or action ts',
        );
      }
      return SlackProjected(
        SlackCardPress(
          workspace: interaction.workspace,
          enterprise: interaction.enterprise,
          user: interaction.user,
          channel: channel,
          threadTs: thread,
          cardTs: containerMessageTs,
          cardAuthor: interaction.messageAuthor,
          button: SlackCardButton.of(action.actionId)!, // the only action
          secretSha256: secretSha256,
          actionTs: actionTs,
        ),
      );
  }
}

/// The thread a card's buttons name as their [blockId]; null when it isn't a
/// `ts`, such as an id Slack made up.
SlackTs? _threadIn(SlackBlockId blockId) =>
    _ts.hasMatch('$blockId') ? SlackTs.parse('$blockId') : null;

final _ts = RegExp(r'^[0-9]+\.[0-9]+$');

/// One delivery as recorded. [toJson] is the whole of what is written, and
/// [SlackProjection.decode] reads it back.
sealed class SlackProjection {
  const SlackProjection();

  JsonObject toJson();

  /// [bytes] as the relay recorded them. Throws a [FormatException] for
  /// anything [toJson] doesn't write, one of Slack's own bodies among them.
  static SlackProjection decode(Uint8List bytes) =>
      JsonObject.decode(utf8.decode(bytes)).strictly((r) {
        if (r.integer(_versionKey) != _version) {
          throw const FormatException('not this version of Slack projection');
        }
        return switch (r.parsed(
          _kindKey,
          _Kind.parse,
          const WantedPhrase('a kind of Slack projection'),
        )) {
          _Kind.message => SlackProjectedMessage(
            SlackMessage(
              workspace: r.parsed('workspace', SlackWorkspaceId.parse, _anId),
              enterprise: r.parsedOrNull(
                'enterprise',
                SlackEnterpriseId.parse,
                _anId,
              ),
              deliveredForUser: r.parsedOrNull(
                'deliveredForUser',
                SlackUserId.parse,
                _anId,
              ),
              channel: r.parsed('channel', SlackChannelId.parse, _anId),
              channelType: r.parsedOrNull(
                'channelType',
                SlackChannelType.parse,
                const WantedPhrase('a channel type'),
              ),
              threadTs: r.parsed('threadTs', SlackTs.parse, _anId),
              eventTs: r.parsedOrNull('ts', SlackTs.parse, _anId),
              user: r.parsedOrNull('user', SlackUserId.parse, _anId),
              botId: r.parsedOrNull('bot', SlackBotId.parse, _anId),
              subtype: r.parsedOrNull(
                'subtype',
                SlackMessageSubtype.parse,
                const WantedPhrase('a message subtype'),
              ),
              text: r.stringOrNull('text'),
            ),
          ),
          _Kind.cardPress => SlackCardPress(
            workspace: r.parsed('workspace', SlackWorkspaceId.parse, _anId),
            enterprise: r.parsedOrNull(
              'enterprise',
              SlackEnterpriseId.parse,
              _anId,
            ),
            user: r.parsed('user', SlackUserId.parse, _anId),
            channel: r.parsed('channel', SlackChannelId.parse, _anId),
            threadTs: r.parsedOrNull('threadTs', SlackTs.parse, _anId),
            cardTs: r.parsed('cardTs', SlackTs.parse, _anId),
            cardAuthor: r.parsedOrNull('cardAuthor', SlackUserId.parse, _anId),
            button: r.parsed(
              'button',
              _buttonOf,
              const WantedPhrase('a card button'),
            ),
            secretSha256: r.parsed(
              'secretSha256',
              ApprovalCardSecretSha256.parse,
              const WantedPhrase('a sha256'),
            ),
            actionTs: r.parsed('actionTs', SlackTs.parse, _anId),
          ),
          _Kind.nothingRead => const SlackNothingRead(),
        };
      });

  static SlackCardButton? _buttonOf(String wire) {
    for (final b in SlackCardButton.values) {
      if (b.button.wire == wire) return b;
    }
    return null;
  }

  JsonObject _of(_Kind kind, Map<String, Object?> fields) => JsonObject.of({
    _versionKey: _version,
    _kindKey: kind.wire,
    for (final MapEntry(:key, :value) in fields.entries) key: ?value,
  });
}

const _versionKey = 'slackProjection';
const _version = 1;
const _kindKey = 'kind';
const _anId = WantedPhrase('an id');

enum _Kind {
  message('message'),
  cardPress('cardPress'),
  nothingRead('nothingRead');

  const _Kind(this.wire);
  final String wire;

  static _Kind? parse(String wire) {
    for (final k in values) {
      if (k.wire == wire) return k;
    }
    return null;
  }
}

/// A message, as Slack sent it in a `message` event: its text, never its
/// blocks, since the bot's own approval card arrives as one and its blocks
/// hold the secrets.
final class SlackProjectedMessage extends SlackProjection {
  const SlackProjectedMessage(this.message);

  final SlackMessage message;

  @override
  JsonObject toJson() => _of(_Kind.message, {
    'workspace': '${message.workspace}',
    'enterprise': message.enterprise?.toString(),
    'deliveredForUser': message.deliveredForUser?.toString(),
    'channel': '${message.channel}',
    'channelType': message.channelType?.wireName,
    'threadTs': '${message.threadTs}',
    'ts': message.eventTs?.toString(),
    'user': message.user?.toString(),
    'bot': message.botId?.toString(),
    'subtype': message.subtype?.wireName,
    'text': message.text,
  });
}

/// A press on an approval card's Approve or Refuse.
final class SlackCardPress extends SlackProjection {
  const SlackCardPress({
    required this.workspace,
    required this.enterprise,
    required this.user,
    required this.channel,
    required this.threadTs,
    required this.cardTs,
    required this.cardAuthor,
    required this.button,
    required this.secretSha256,
    required this.actionTs,
  });

  final SlackWorkspaceId workspace;
  final SlackEnterpriseId? enterprise;

  /// Who pressed.
  final SlackUserId user;

  final SlackChannelId channel;

  /// The thread the card is in, as its buttons' `block_id` says; null in a
  /// DM.
  final SlackTs? threadTs;

  /// The card's own `ts`.
  final SlackTs cardTs;

  /// The bot user that posted the card, when Slack says.
  final SlackUserId? cardAuthor;

  final SlackCardButton button;

  /// The sha256 of the secret the button brought back, never the secret.
  final ApprovalCardSecretSha256 secretSha256;

  /// When it was pressed, as Slack names this one action.
  final SlackTs actionTs;

  @override
  JsonObject toJson() => _of(_Kind.cardPress, {
    'workspace': '$workspace',
    'enterprise': enterprise?.toString(),
    'user': '$user',
    'channel': '$channel',
    'threadTs': threadTs?.toString(),
    'cardTs': '$cardTs',
    'cardAuthor': cardAuthor?.toString(),
    'button': button.button.wire,
    'secretSha256': secretSha256.hex,
    'actionTs': '$actionTs',
  });
}

/// A delivery the translator reads nothing of, so nothing of it is kept.
final class SlackNothingRead extends SlackProjection {
  const SlackNothingRead();

  @override
  JsonObject toJson() => _of(_Kind.nothingRead, const {});
}
