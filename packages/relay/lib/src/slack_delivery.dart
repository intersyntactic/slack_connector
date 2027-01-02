/// Reading one Slack delivery's bytes, once its signature has been checked.
/// Pure: no signature, no clock and no wake set.
///
/// The bytes carry no content type, so the shape is sniffed: a body whose
/// first non-space byte is `{` is JSON (Events API), anything else is a
/// form. A form is a slash command's fields, or an interaction's, whose one
/// `payload` field holds JSON. Slack sends only those.
///
/// Every field read must be the type Slack sends when it is present, or the
/// delivery is [SlackMalformed]: one read as absent instead could place a
/// reply as a new thread, a person's message as no one's, or a subtype as a
/// plain send. For an id or ts, absent means no key, JSON null, or an empty
/// string: a form field can't be null, so empty is the only way a form can
/// say "none".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ApprovalCardSecret;

import 'slack_event.dart';

import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';

import 'slack_interaction.dart';
import 'slack_response_url.dart';

/// What one delivery's bytes say.
sealed class SlackDelivery {
  const SlackDelivery();
}

/// An event or command a [SlackEvent] covers.
final class SlackDeliveredEvent extends SlackDelivery {
  const SlackDeliveredEvent(this.event);
  final SlackEvent event;
}

/// An interaction a [SlackInteraction] covers.
final class SlackDeliveredInteraction extends SlackDelivery {
  const SlackDeliveredInteraction(this.interaction);
  final SlackInteraction interaction;
}

/// The one-time `url_verification` handshake: answer with [challenge].
final class SlackHandshake extends SlackDelivery {
  const SlackHandshake(this.challenge);
  final String challenge;
}

/// Well-formed, but not something a [SlackEvent] covers: another payload
/// type, another event type, a reaction on a file. [reason] is for a log.
final class SlackNotCovered extends SlackDelivery {
  const SlackNotCovered(this.workspace, this.reason);

  /// The workspace's team id: every delivery but the handshake names one.
  final SlackWorkspaceId workspace;

  final String reason;
}

/// Not a delivery Slack sends: bad JSON, no team, a field missing. [reason]
/// is for a log, never a response body.
final class SlackMalformed extends SlackDelivery {
  const SlackMalformed(this.reason);
  final String reason;
}

/// Reads [bytes] as Slack sent them. Never throws.
///
/// A lone surrogate, a noncharacter or a byte that isn't UTF-8 is read as
/// U+FFFD, in a key or a value: no JSON the logbook holds can carry one, and
/// refusing the delivery would lose what a person said.
SlackDelivery readSlackDelivery(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  final JsonObject payload;
  if (text.trimLeft().startsWith('{')) {
    // The decoder's refusals repeat nothing the sender wrote.
    try {
      payload = JsonObject.decodeReplacingNonInterchangeCharacters(text);
    } on FormatException catch (e) {
      return SlackMalformed('json body: ${e.message}');
    }
  } else {
    final fields = _formFields(bytes);
    if (fields == null) {
      return const SlackMalformed(
        'form body is not form-encoded, or names a field twice',
      );
    }
    switch (fields) {
      // An interaction: the form's one field of note holds its JSON. A
      // slash command's form never has a `payload`.
      case {'payload': final String json} when !fields.containsKey('command'):
        try {
          payload = JsonObject.decodeReplacingNonInterchangeCharacters(json);
        } on FormatException catch (e) {
          return SlackMalformed('interaction payload: ${e.message}');
        }
      default:
        payload = JsonObject.of(fields);
    }
  }

  try {
    return _typed(payload);
  } on JsonFieldException catch (e) {
    return SlackMalformed('${e.path} is present but not valid');
  }
}

/// [payload] read as its type; throws [JsonFieldException] for a field that
/// is present but not valid.
SlackDelivery _typed(JsonObject payload) {
  final type = _PayloadType.of(payload);
  // No team_id on the handshake: the app may not be installed anywhere yet.
  if (type == _PayloadType.urlVerification) {
    return switch (_presentText(payload.valueOrNull('challenge'))) {
      final challenge? => SlackHandshake(challenge),
      null => const SlackMalformed('url_verification missing challenge'),
    };
  }
  final team = _teamIdOf(payload);
  if (team == null) return const SlackMalformed('no team_id in payload');
  final enterprise =
      _parsed(payload.valueOrNull('enterprise_id'), SlackEnterpriseId.parse) ??
      switch (payload.objectOrNull('enterprise')) {
        final e? => _parsed(e.valueOrNull('id'), SlackEnterpriseId.parse),
        null => null,
      };

  return switch (type) {
    _PayloadType.eventCallback => _event(payload, team, enterprise),
    _PayloadType.command => _command(payload, team, enterprise),
    _PayloadType.messageAction => _shortcut(payload, team, enterprise),
    _PayloadType.blockActions => _blockActions(payload, team, enterprise),
    _PayloadType.urlVerification || null => SlackNotCovered(
      team,
      'payload type "${payload.stringOrNull('type')}"',
    ),
  };
}

/// The payload shapes a [SlackEvent] can be read from.
enum _PayloadType {
  urlVerification('url_verification'),
  eventCallback('event_callback'),

  /// A slash command's form, which has no `type`, only a `command`.
  command(null),

  /// A message shortcut, from a form's `payload`.
  messageAction('message_action'),

  /// An element in a message's blocks used, from a form's `payload`.
  blockActions('block_actions');

  const _PayloadType(this.wireName);

  /// The `type` Slack sends; null for [command], which has none.
  final String? wireName;

  /// The type [payload] names, else [command] when it has a `command`.
  /// Throws [JsonFieldException] for a `type` or `command` that is not a
  /// string.
  static _PayloadType? of(JsonObject payload) {
    final wire = payload.stringOrNull('type');
    for (final t in values) {
      if (t.wireName != null && t.wireName == wire) return t;
    }
    return payload.stringOrNull('command') == null ? null : command;
  }
}

/// A form body's fields: `&`-separated `name=value`, `+` for a space,
/// `%XX` for a byte, the bytes UTF-8. Null for a body that isn't one, or that
/// names a field twice: with a later field winning, one signed body could be
/// read two ways, as a JSON key named twice could. Read by hand rather than
/// with Uri.splitQueryString,
/// which throws an Error (not an Exception) on a bad `%` or a raw character
/// above 127, and an Error ends a relay.
Map<String, String>? _formFields(Uint8List body) {
  final fields = <String, String>{};
  var start = 0;
  for (var i = 0; i <= body.length; i++) {
    if (i < body.length && body[i] != 0x26) continue; // '&'
    if (i > start) {
      final pair = Uint8List.sublistView(body, start, i);
      final eq = pair.indexOf(0x3d); // '='
      final name = _formDecode(
        eq < 0 ? pair : Uint8List.sublistView(pair, 0, eq),
      );
      final value = eq < 0
          ? ''
          : _formDecode(Uint8List.sublistView(pair, eq + 1));
      if (name == null || value == null || fields.containsKey(name)) {
        return null;
      }
      fields[name] = value;
    }
    start = i + 1;
  }
  return fields;
}

/// One form component, decoded, with U+FFFD for what [readSlackDelivery]
/// replaces; null for a bad `%`.
String? _formDecode(Uint8List encoded) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < encoded.length; i++) {
    final b = encoded[i];
    if (b == 0x2b) {
      out.addByte(0x20); // '+' is a space
    } else if (b == 0x25) {
      if (i + 2 >= encoded.length) return null;
      final hi = _hexDigit(encoded[i + 1]);
      final lo = _hexDigit(encoded[i + 2]);
      if (hi == null || lo == null) return null;
      out.addByte(hi << 4 | lo);
      i += 2;
    } else {
      out.addByte(b);
    }
  }
  return replaceNonInterchangeCharacters(
    utf8.decode(out.takeBytes(), allowMalformed: true),
  );
}

int? _hexDigit(int c) => switch (c) {
  >= 0x30 && <= 0x39 => c - 0x30,
  >= 0x41 && <= 0x46 => c - 0x37,
  >= 0x61 && <= 0x66 => c - 0x57,
  _ => null,
};

/// [field] as text; null when it is absent (as JSON null is, read with
/// valueOrNull) or empty. Throws [JsonFieldException] when it is present but
/// not a string.
String? _presentText(JsonValue? field) => switch (field?.asString()) {
  null || '' => null,
  final text => text,
};

/// [field] read by [parse]; null when it is absent, JSON null or empty.
/// Throws [JsonFieldException] when it is present but not a string, or
/// [parse] refuses it.
T? _parsed<T extends Object>(JsonValue? field, T? Function(String) parse) =>
    switch ((field, _presentText(field))) {
      (final at?, final text?) =>
        parse(text) ??
            (throw JsonFieldException.at(at.path, const WantedPhrase('valid'))),
      _ => null,
    };

/// `team_id`, else `team.id`, else, for an interaction from an org-wide
/// install, whose `team` is null, `user.team_id`.
SlackWorkspaceId? _teamIdOf(JsonObject payload) =>
    _parsed(payload.valueOrNull('team_id'), SlackWorkspaceId.parse) ??
    switch (payload.objectOrNull('team')) {
      final team? => _parsed(team.valueOrNull('id'), SlackWorkspaceId.parse),
      null => null,
    } ??
    switch (payload.objectOrNull('user')) {
      final user? => _parsed(
        user.valueOrNull('team_id'),
        SlackWorkspaceId.parse,
      ),
      null => null,
    };

/// The first authorization's `user_id`. Slack sends one authorization per
/// delivery; the full list is fetched from `apps.event.authorizations.list`.
SlackUserId? _deliveredForUserOf(JsonObject payload) =>
    switch (payload.objectsOrNull('authorizations')) {
      [final first, ...] => _parsed(
        first.valueOrNull('user_id'),
        SlackUserId.parse,
      ),
      _ => null,
    };

/// An event's Enterprise Grid org: `context_enterprise_id`, the org the app
/// receives the event through, else the first authorization's, which names
/// only one of the installations that can see the event. A person's actor id
/// holds it, so an event and an interaction must agree on it.
SlackEnterpriseId? _eventEnterpriseOf(JsonObject payload) =>
    _parsed(
      payload.valueOrNull('context_enterprise_id'),
      SlackEnterpriseId.parse,
    ) ??
    switch (payload.objectsOrNull('authorizations')) {
      [final first, ...] => _parsed(
        first.valueOrNull('enterprise_id'),
        SlackEnterpriseId.parse,
      ),
      _ => null,
    };

/// A message event's `subtype` when it says the message changed rather than
/// arrived: each is its own case, read from its own fields.
enum _MessageChange {
  edited('message_changed'),
  deleted('message_deleted');

  const _MessageChange(this.wireName);
  final String wireName;

  static _MessageChange? parse(String? wireName) {
    for (final c in values) {
      if (c.wireName == wireName) return c;
    }
    return null;
  }
}

SlackDelivery _event(
  JsonObject payload,
  SlackWorkspaceId team,
  SlackEnterpriseId? onEnvelope,
) {
  final event = payload.objectOrNull('event');
  if (event == null) {
    return const SlackMalformed('event_callback has no event object');
  }
  final wireType = event.stringOrNull('type');
  final type = wireType == null ? null : SlackEventType.parse(wireType);
  final deliveredForUser = _deliveredForUserOf(payload);
  final enterprise = onEnvelope ?? _eventEnterpriseOf(payload);
  switch (type) {
    case null:
      return SlackNotCovered(team, 'event type "$wireType"');
    case SlackEventType.reactionAdded || SlackEventType.reactionRemoved:
      return _reaction(event, type, team, enterprise, deliveredForUser);
    case SlackEventType.appMention || SlackEventType.message:
      break;
  }
  final channel = _parsed(event.valueOrNull('channel'), SlackChannelId.parse);
  if (channel == null) return const SlackMalformed('event missing channel');
  final wireSubtype = event.stringOrNull('subtype');
  switch (_MessageChange.parse(wireSubtype)) {
    case _MessageChange.edited:
      return _edited(event, team, channel, enterprise, deliveredForUser);
    case _MessageChange.deleted:
      return _deleted(event, team, channel, enterprise, deliveredForUser);
    case null:
      break;
  }
  final ts = _parsed(event.valueOrNull('ts'), SlackTs.parse);
  final threadTs = _parsed(event.valueOrNull('thread_ts'), SlackTs.parse);
  // The conversation anchor: thread_ts when the event is already in a
  // thread, the message's own ts when it is top-level and will seed one.
  final anchor = threadTs ?? ts;
  if (anchor == null) {
    return const SlackMalformed('event missing ts and thread_ts');
  }
  return SlackDeliveredEvent(
    SlackMessage(
      workspace: team,
      channel: channel,
      threadTs: anchor,
      enterprise: enterprise,
      deliveredForUser: deliveredForUser,
      mention: type == SlackEventType.appMention,
      user: _parsed(event.valueOrNull('user'), SlackUserId.parse),
      botId: _parsed(event.valueOrNull('bot_id'), SlackBotId.parse),
      channelType: _channelTypeOf(event),
      text: event.stringOrNull('text'),
      eventTs: ts,
      subtype: wireSubtype == null
          ? null
          : SlackMessageSubtype.parse(wireSubtype),
      rawThreadTs: threadTs,
    ),
  );
}

/// `channel_type`; null when it is absent or a type [SlackChannelType]
/// doesn't name. Throws [JsonFieldException] when it is not a string.
SlackChannelType? _channelTypeOf(JsonObject event) =>
    switch (event.stringOrNull('channel_type')) {
      final wire? => SlackChannelType.parse(wire),
      null => null,
    };

/// A `message_changed`, read from the message it nests: the outer event has
/// only the channel and the time of the edit.
SlackDelivery _edited(
  JsonObject event,
  SlackWorkspaceId team,
  SlackChannelId channel,
  SlackEnterpriseId? enterprise,
  SlackUserId? deliveredForUser,
) {
  final message = event.objectOrNull('message');
  if (message == null) {
    return const SlackMalformed('message_changed has no message object');
  }
  final messageTs = _parsed(message.valueOrNull('ts'), SlackTs.parse);
  final edited = message.objectOrNull('edited') ?? JsonObject.empty;
  final editTs =
      _parsed(edited.valueOrNull('ts'), SlackTs.parse) ??
      _parsed(event.valueOrNull('ts'), SlackTs.parse);
  if (messageTs == null || editTs == null) {
    return const SlackMalformed('message_changed missing message.ts or ts');
  }
  final threadTs = _parsed(message.valueOrNull('thread_ts'), SlackTs.parse);
  return SlackDeliveredEvent(
    SlackMessageEdited(
      workspace: team,
      channel: channel,
      enterprise: enterprise,
      deliveredForUser: deliveredForUser,
      threadTs: threadTs ?? messageTs,
      rawThreadTs: threadTs,
      messageTs: messageTs,
      editTs: editTs,
      author: _parsed(message.valueOrNull('user'), SlackUserId.parse),
      botId: _parsed(message.valueOrNull('bot_id'), SlackBotId.parse),
      editedBy: _parsed(edited.valueOrNull('user'), SlackUserId.parse),
      channelType: _channelTypeOf(event),
      text: message.stringOrNull('text'),
      previousText: event
          .objectOrNull('previous_message')
          ?.stringOrNull('text'),
    ),
  );
}

/// A `message_deleted`: `deleted_ts` names the message, and only a
/// `previous_message`, which Slack doesn't document, places it in a thread.
SlackDelivery _deleted(
  JsonObject event,
  SlackWorkspaceId team,
  SlackChannelId channel,
  SlackEnterpriseId? enterprise,
  SlackUserId? deliveredForUser,
) {
  final deletedTs = _parsed(event.valueOrNull('deleted_ts'), SlackTs.parse);
  final deletionTs = _parsed(event.valueOrNull('ts'), SlackTs.parse);
  if (deletedTs == null || deletionTs == null) {
    return const SlackMalformed('message_deleted missing deleted_ts or ts');
  }
  final previous = event.objectOrNull('previous_message');
  return SlackDeliveredEvent(
    SlackMessageDeleted(
      workspace: team,
      channel: channel,
      enterprise: enterprise,
      deliveredForUser: deliveredForUser,
      deletedTs: deletedTs,
      deletionTs: deletionTs,
      threadTs: switch (previous) {
        null => null,
        final p =>
          _parsed(p.valueOrNull('thread_ts'), SlackTs.parse) ?? deletedTs,
      },
      previousAuthor: switch (previous) {
        null => null,
        final p => _parsed(p.valueOrNull('user'), SlackUserId.parse),
      },
      previousText: previous?.stringOrNull('text'),
      channelType: _channelTypeOf(event),
    ),
  );
}

/// A reaction `item.type` that names a message, the one item covered.
const _messageItemType = 'message';

/// Reaction events put the target under `event.item` and carry no
/// `thread_ts`: placing one needs a lookup by `(channel, targetTs)`, which
/// is the consumer's.
SlackDelivery _reaction(
  JsonObject event,
  SlackEventType type,
  SlackWorkspaceId team,
  SlackEnterpriseId? enterprise,
  SlackUserId? deliveredForUser,
) {
  final item = event.objectOrNull('item');
  if (item == null) {
    return const SlackMalformed('reaction event missing item');
  }
  // Only message reactions are covered; `file`/`file_comment` items are not.
  final itemType = item.stringOrNull('type');
  if (itemType != _messageItemType) {
    return SlackNotCovered(team, 'reaction on non-message item "$itemType"');
  }
  final channel = _parsed(item.valueOrNull('channel'), SlackChannelId.parse);
  if (channel == null) {
    return const SlackMalformed('reaction item missing channel or ts');
  }
  final user = _parsed(event.valueOrNull('user'), SlackUserId.parse);
  final reaction = _parsed(
    event.valueOrNull('reaction'),
    SlackReactionName.parse,
  );
  final eventTs = _parsed(event.valueOrNull('event_ts'), SlackTs.parse);
  if (user == null || reaction == null || eventTs == null) {
    return const SlackMalformed(
      'reaction event missing user, reaction or event_ts',
    );
  }
  final targetTs = _parsed(item.valueOrNull('ts'), SlackTs.parse);
  if (targetTs == null) {
    return const SlackMalformed('reaction item missing channel or ts');
  }
  return SlackDeliveredEvent(
    type == SlackEventType.reactionAdded
        ? SlackReactionAdded(
            workspace: team,
            channel: channel,
            enterprise: enterprise,
            deliveredForUser: deliveredForUser,
            user: user,
            reaction: reaction,
            targetTs: targetTs,
            eventTs: eventTs,
          )
        : SlackReactionRemoved(
            workspace: team,
            channel: channel,
            enterprise: enterprise,
            deliveredForUser: deliveredForUser,
            user: user,
            reaction: reaction,
            targetTs: targetTs,
            eventTs: eventTs,
          ),
  );
}

SlackDelivery _command(
  JsonObject payload,
  SlackWorkspaceId team,
  SlackEnterpriseId? enterprise,
) {
  final command = _parsed(
    payload.valueOrNull('command'),
    SlackCommandName.parse,
  );
  final channel = _parsed(
    payload.valueOrNull('channel_id'),
    SlackChannelId.parse,
  );
  final user = _parsed(payload.valueOrNull('user_id'), SlackUserId.parse);
  if (command == null || channel == null || user == null) {
    return const SlackMalformed(
      'command missing command, channel_id or user_id',
    );
  }
  final responseUrl = _optionalResponseUrl(payload);
  if (responseUrl == null) {
    return const SlackMalformed('command $_responseUrlNotSlacks');
  }
  return SlackDeliveredEvent(
    SlackCommand(
      workspace: team,
      channel: channel,
      enterprise: enterprise,
      user: user,
      command: command,
      // Present only when Slack passes it; absent for a top-level command.
      threadTs: _parsed(payload.valueOrNull('thread_ts'), SlackTs.parse),
      text: payload.stringOrNull('text') ?? '',
      triggerId: _parsed(
        payload.valueOrNull('trigger_id'),
        SlackTriggerId.parse,
      ),
      responseUrl: responseUrl.url,
    ),
  );
}

/// [payload]'s `response_url` where it may be absent: `url` null when it is
/// absent, JSON null or empty, as outside a message. Null, refused, when it
/// is a URL that is not Slack's. Throws [JsonFieldException] when it is present
/// but not a string.
({SlackResponseUrl? url})? _optionalResponseUrl(JsonObject payload) {
  final wire = _presentText(payload.valueOrNull('response_url'));
  if (wire == null) return (url: null);
  final url = SlackResponseUrl.parse(wire);
  return url == null ? null : (url: url);
}

/// `user.id`: an interaction's user is an object, not a string.
SlackUserId? _interactionUserOf(JsonObject payload) =>
    switch (payload.objectOrNull('user')) {
      final user? => _parsed(user.valueOrNull('id'), SlackUserId.parse),
      null => null,
    };

/// A `message_action`: the message is under `message`, the channel under
/// `channel.id`.
SlackDelivery _shortcut(
  JsonObject payload,
  SlackWorkspaceId team,
  SlackEnterpriseId? enterprise,
) {
  final user = _interactionUserOf(payload);
  final callbackId = _parsed(
    payload.valueOrNull('callback_id'),
    SlackCallbackId.parse,
  );
  final responseUrl = _presentText(payload.valueOrNull('response_url'));
  final channelObject = payload.objectOrNull('channel');
  final channel = channelObject == null
      ? null
      : _parsed(channelObject.valueOrNull('id'), SlackChannelId.parse);
  final message = payload.objectOrNull('message');
  final messageTs =
      (message == null
          ? null
          : _parsed(message.valueOrNull('ts'), SlackTs.parse)) ??
      _parsed(payload.valueOrNull('message_ts'), SlackTs.parse);
  if (user == null ||
      callbackId == null ||
      responseUrl == null ||
      channel == null ||
      messageTs == null) {
    return const SlackMalformed(
      'message_action missing user.id, callback_id, response_url, '
      'channel.id or message.ts',
    );
  }
  final parsedResponseUrl = SlackResponseUrl.parse(responseUrl);
  if (parsedResponseUrl == null) {
    return const SlackMalformed('message_action $_responseUrlNotSlacks');
  }
  final threadTs = message == null
      ? null
      : _parsed(message.valueOrNull('thread_ts'), SlackTs.parse);
  return SlackDeliveredInteraction(
    SlackMessageShortcut(
      workspace: team,
      enterprise: enterprise,
      user: user,
      callbackId: callbackId,
      channel: channel,
      messageTs: messageTs,
      threadTs: threadTs ?? messageTs,
      rawThreadTs: threadTs,
      messageAuthor: message == null
          ? null
          : _parsed(message.valueOrNull('user'), SlackUserId.parse),
      messageText: message?.stringOrNull('text'),
      responseUrl: parsedResponseUrl,
    ),
  );
}

/// A `block_actions`: what was used is under `actions`, the message holding
/// it under `container`, and `message` when Slack sends it.
SlackDelivery _blockActions(
  JsonObject payload,
  SlackWorkspaceId team,
  SlackEnterpriseId? enterprise,
) {
  final user = _interactionUserOf(payload);
  if (user == null) {
    return const SlackMalformed('block_actions missing user.id');
  }
  final wireActions = payload.objectsOrNull('actions') ?? const [];
  if (wireActions.isEmpty) {
    return const SlackMalformed('block_actions has no actions');
  }
  final actions = <SlackBlockAction>[];
  for (final wire in wireActions) {
    switch (_blockAction(wire)) {
      case _ActionRead(:final action):
        actions.add(action);
      case _ActionUnreadable(:final reason):
        return SlackMalformed('block_actions action $reason');
    }
  }
  final responseUrl = _optionalResponseUrl(payload);
  if (responseUrl == null) {
    return const SlackMalformed('block_actions $_responseUrlNotSlacks');
  }
  final container = payload.objectOrNull('container') ?? JsonObject.empty;
  final channelObject = payload.objectOrNull('channel');
  final message = payload.objectOrNull('message');
  return SlackDeliveredInteraction(
    SlackBlockActions(
      workspace: team,
      enterprise: enterprise,
      user: user,
      actions: actions,
      channel:
          (channelObject == null
              ? null
              : _parsed(
                  channelObject.valueOrNull('id'),
                  SlackChannelId.parse,
                )) ??
          _parsed(container.valueOrNull('channel_id'), SlackChannelId.parse),
      containerMessageTs: _parsed(
        container.valueOrNull('message_ts'),
        SlackTs.parse,
      ),
      isEphemeral: container.booleanOrNull('is_ephemeral') ?? false,
      threadTs:
          (message == null
              ? null
              : _parsed(message.valueOrNull('thread_ts'), SlackTs.parse)) ??
          _parsed(container.valueOrNull('thread_ts'), SlackTs.parse),
      messageAuthor: message == null
          ? null
          : _parsed(message.valueOrNull('user'), SlackUserId.parse),
      responseUrl: responseUrl.url,
    ),
  );
}

const _responseUrlNotSlacks =
    'response_url is not an https URL on hooks.slack.com';

/// One of `actions` read, or why it couldn't be.
sealed class _BlockActionRead {
  const _BlockActionRead();
}

final class _ActionRead extends _BlockActionRead {
  const _ActionRead(this.action);
  final SlackBlockAction action;
}

final class _ActionUnreadable extends _BlockActionRead {
  const _ActionUnreadable(this.reason);
  final String reason;
}

/// Throws [JsonFieldException] for a field that is present but not valid.
_BlockActionRead _blockAction(JsonObject wire) {
  final actionId = _parsed(wire.valueOrNull('action_id'), SlackActionId.parse);
  final blockId = _parsed(wire.valueOrNull('block_id'), SlackBlockId.parse);
  final type = _parsed(wire.valueOrNull('type'), SlackBlockElementType.parse);
  if (actionId == null || blockId == null || type == null) {
    return const _ActionUnreadable('missing action_id, block_id or type');
  }
  final actionTs = _parsed(wire.valueOrNull('action_ts'), SlackTs.parse);
  final action = _blockActionOf(wire, actionId, blockId, type, actionTs);
  return action == null
      ? const _ActionUnreadable('selected_option has no string value')
      : _ActionRead(action);
}

/// The block element types a [SlackBlockAction] case covers. Every other
/// type is [SlackBlockActionNotCovered], whatever fields it carries.
enum _CoveredElement {
  button('button'),

  /// The elements that report one pick as `selected_option`.
  staticSelect('static_select'),
  externalSelect('external_select'),
  radioButtons('radio_buttons'),
  overflow('overflow');

  const _CoveredElement(this.wireName);
  final String wireName;

  static _CoveredElement? of(SlackBlockElementType type) {
    for (final e in values) {
      if (e.wireName == '$type') return e;
    }
    return null;
  }
}

/// The case for [action], decided by its declared [type] alone; null for
/// an option element whose `selected_option` has no string `value`. Throws
/// [JsonFieldException] when `selected_option` is neither null nor an
/// object.
SlackBlockAction? _blockActionOf(
  JsonObject action,
  SlackActionId actionId,
  SlackBlockId blockId,
  SlackBlockElementType type,
  SlackTs? actionTs,
) {
  final notCovered = SlackBlockActionNotCovered(
    actionId: actionId,
    blockId: blockId,
    actionTs: actionTs,
    type: type,
  );
  switch (_CoveredElement.of(type)) {
    case null:
      return notCovered;
    case _CoveredElement.button:
      return SlackButtonClicked(
        actionId: actionId,
        blockId: blockId,
        actionTs: actionTs,
        cardSecretSha256: switch (action.stringOrNull('value')) {
          final value? => ApprovalCardSecret.parse(value)?.sha256,
          null => null,
        },
      );
    case _CoveredElement.staticSelect ||
        _CoveredElement.externalSelect ||
        _CoveredElement.radioButtons ||
        _CoveredElement.overflow:
      break;
  }
  // The pick, or null when it was cleared. `has` tells a null, which means
  // cleared, from no key at all.
  if (!action.has('selected_option')) return notCovered;
  final option = action.objectOrNull('selected_option');
  if (option == null) {
    return SlackOptionCleared(
      actionId: actionId,
      blockId: blockId,
      actionTs: actionTs,
    );
  }
  final value = option.stringOrNull('value');
  if (value == null) return null;
  return SlackOptionChosen(
    actionId: actionId,
    blockId: blockId,
    actionTs: actionTs,
    value: value,
    text: option.objectOrNull('text')?.stringOrNull('text'),
  );
}
