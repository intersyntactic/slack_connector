import 'dart:convert';
import 'dart:typed_data';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        ApprovalCardSecret,
        ApprovedVerdict,
        ConversationKind,
        HeldOffVerdict,
        PostEndpoint;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_slack_relay/is_slack_relay.dart';
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:is_slack_relay/is_slack_relay.dart' as relay;
import 'package:test/test.dart';

const team = 'T0TEAM';
const channel = 'C0DEPLOYS';
const dm = 'D0ADA';
const ourBot = 'U0BOT';

/// A message as the relay's parse hands it on.
relay.SlackMessage said({
  required String ts,
  String? threadTs,
  String? user = 'U0ADA',
  String text = 'deployed checkout-v2 to staging, needs e2e',
  String inChannel = channel,
  relay.SlackChannelType? channelType = relay.SlackChannelType.channel,
  relay.SlackMessageSubtype? subtype,
  String? botId,
  String? deliveredForUser = ourBot,
  String? enterprise,
  bool mention = false,
}) => relay.SlackMessage(
  mention: mention,
  workspace: SlackWorkspaceId.parse(team)!,
  channel: SlackChannelId.parse(inChannel)!,
  threadTs: SlackTs.parse(threadTs ?? ts)!,
  rawThreadTs: SlackTs.parse(threadTs ?? ''),
  user: SlackUserId.parse(user ?? ''),
  text: text,
  eventTs: SlackTs.parse(ts),
  subtype: subtype,
  botId: SlackBotId.parse(botId ?? ''),
  channelType: channelType,
  deliveredForUser: SlackUserId.parse(deliveredForUser ?? ''),
  enterprise: SlackEnterpriseId.parse(enterprise ?? ''),
);

relay.SlackReactionAdded reacted(
  String emoji,
  String targetTs, {
  String eventTs = '1800000099.000100',
}) => relay.SlackReactionAdded(
  workspace: SlackWorkspaceId.parse(team)!,
  channel: SlackChannelId.parse(channel)!,
  user: SlackUserId.parse('U0BEA')!,
  reaction: SlackReactionName.parse(emoji)!,
  targetTs: SlackTs.parse(targetTs)!,
  eventTs: SlackTs.parse(eventTs)!,
  deliveredForUser: SlackUserId.parse(ourBot),
);

/// Where posts in answer to [e] go in Slack, `<channel>/<thread>` or `<channel>`;
/// null when it names no Slack conversation.
String? postsTo(AddressedEvent e) => switch (e.postEndpoint) {
  final to? when to == slackPostEndpointFrom(to) => [
    to.pinned(slackChannelPin),
    ?to.pinned(slackThreadPin),
  ].join('/'),
  _ => null,
};

/// The endpoint [slackPostEndpoint] makes for [to]'s channel and thread, to
/// check an endpoint is exactly one it makes; null when [to] names no Slack
/// channel.
PostEndpoint? slackPostEndpointFrom(PostEndpoint to) =>
    switch (SlackChannelId.parse(to.pinned(slackChannelPin) ?? '')) {
      final channel? => slackPostEndpoint(
        channel,
        thread: SlackTs.parse(to.pinned(slackThreadPin) ?? ''),
      ),
      null => null,
    };

/// What the translator makes of Slack's [bytes], as the relay records them.
Translation translated(List<int> bytes) =>
    switch (readSlackDelivery(Uint8List.fromList(bytes))) {
      SlackDeliveredEvent(:final event) => translatedEvent(event),
      SlackDeliveredInteraction(:final interaction) => translatedProjecting(
        projectSlackInteraction(interaction),
      ),
      // The check records these two as nothing read.
      SlackHandshake() || SlackNotCovered() => translatedProjecting(
        const SlackProjected(SlackNothingRead()),
      ),
      SlackMalformed(:final reason) => fail('malformed: $reason'),
    };

Translation translatedEvent(relay.SlackEvent event) =>
    translatedProjecting(projectSlackEvent(event));

Translation translatedProjecting(SlackProjecting projecting) =>
    switch (projecting) {
      SlackProjected(:final projection) => translatedRecorded(
        utf8.encode(jsonEncode(projection.toJson())),
      ),
      SlackCardPressUnusable(:final reason) => fail('unusable: $reason'),
    };

/// What the translator makes of [recorded], the bytes a relay recorded.
Translation translatedRecorded(List<int> recorded) =>
    const SlackEventTranslator()
        .translate(
          RelayedEvent(
            source: slackEventSource,
            bytes: Uint8List.fromList(recorded),
          ),
        )
        .items
        .single;

/// What [event] is translated as, a message said.
MessageSaid message(relay.SlackEvent event) => switch (translatedEvent(event)) {
  Translated(event: final MessageSaid m) => m,
  final other => fail('not a message said: $other'),
};

/// Slack's bytes for a channel message whose text is [jsonText], JSON
/// written by hand so it can hold what jsonEncode wouldn't.
List<int> messageBytes(List<int> jsonText) => [
  ...utf8.encode(
    '{"type":"event_callback","team_id":"$team",'
    '"authorizations":[{"user_id":"$ourBot"}],'
    '"event":{"type":"message","channel":"$channel",'
    '"channel_type":"channel","user":"U0ADA","ts":"1800000001.000100",'
    '"text":"',
  ),
  ...jsonText,
  ...utf8.encode('"}}'),
];

void main() {
  test('Slack\'s own bytes, through the relay\'s parse, are said', () {
    final t = translated(
      messageBytes(utf8.encode('deployed checkout-v2 to staging, needs e2e')),
    );
    final m = (t as Translated).event as MessageSaid;
    expect(m.addressInExternalSystem.value, 'slack:$channel/1800000001.000100');
    expect(m.addressedTo?.value, 'slack:workspace/$team/user/$ourBot');
    expect(m.node.text.text, 'deployed checkout-v2 to staging, needs e2e');
  });

  test('a character no JSON can hold is said as U+FFFD, not lost', () {
    for (final (name, text, said) in [
      ('raw U+FDD0', utf8.encode('a﷐b'), 'a�b'),
      ('an escaped lone surrogate', utf8.encode(r'a\ud800b'), 'a�b'),
      // Its three bytes are each no UTF-8.
      ('a raw lone surrogate', [0x61, 0xed, 0xa0, 0x80, 0x62], 'a���b'),
    ]) {
      final t = translated(messageBytes(text)) as Translated;
      expect((t.event as MessageSaid).node.text.text, said, reason: name);
    }
  });

  test('bytes Slack never sends are unreadable, not nothing to admit', () {
    expect(translatedRecorded(utf8.encode('{')), isA<Unreadable>());
    // One of Slack's own bodies, which a relay never records.
    expect(translatedRecorded(messageBytes(const [])), isA<Unreadable>());
  });

  test('a handshake Slack sends is read, and nothing to admit', () {
    expect(
      translated(
        utf8.encode(
          jsonEncode({'type': 'url_verification', 'challenge': 'c0ffee'}),
        ),
      ),
      isA<NothingToAdmit>(),
    );
  });

  test('a channel post is said in its own thread, inside the channel', () {
    final m = message(said(ts: '1800000001.000100'));
    expect(m.addressInExternalSystem.value, 'slack:$channel/1800000001.000100');
    expect(m.containingAddress?.value, 'slack:$channel');
    expect(m.node.author.value, 'slack:workspace/$team/user/U0ADA');
    expect(m.node.source.value, '$channel|1800000001.000100');
    expect(m.key.value, 'message:1800000001.000100');
    expect(m.postEndpoint?.platform, slackPlatform);
    expect(postsTo(m), '$channel/1800000001.000100');
    expect(m.conversationKind, ConversationKind.publicChannel);
    expect(m.byAPerson, WhetherSaidByAPerson.saidByAPerson);
  });

  test('Slack ids are escaped inside the ids this package writes', () {
    final m = message(
      said(ts: '18|0:1', threadTs: 'a/b', user: 'U 0%', inChannel: 'Cé'),
    );
    expect(m.addressInExternalSystem.value, 'slack:C%00e9/a%002fb');
    expect(m.containingAddress?.value, 'slack:C%00e9');
    expect(m.node.author.value, 'slack:workspace/$team/user/U%00200%0025');
    expect(m.node.source.value, 'C%00e9|18%007c0%003a1');
    expect(m.key.value, 'message:18%007c0%003a1');
    // The post goes to the ids themselves, unescaped.
    expect(postsTo(m), 'Cé/a/b');
  });

  test('a thread reply, sent to the channel too or not, is said, and '
      'answered, in its thread', () {
    for (final subtype in [null, relay.SlackMessageSubtype.threadBroadcast]) {
      final m = message(
        said(
          ts: '1800000002.000100',
          threadTs: '1800000001.000100',
          subtype: subtype,
        ),
      );
      expect(
        m.addressInExternalSystem.value,
        'slack:$channel/1800000001.000100',
      );
      expect(postsTo(m), '$channel/1800000001.000100');
    }
  });

  test('a mention is said once, from its message copy, with its kind', () {
    // app_mention, which Slack sends with no channel type.
    expect(
      translatedEvent(
        said(
          ts: '1800000003.000100',
          text: '<@U0BOT> e2e please',
          channelType: null,
          mention: true,
        ),
      ),
      isA<NothingToAdmit>(),
    );
    for (final text in ['<@U0BOT> e2e please', '<@U0BOT|bot> e2e please']) {
      final m = message(said(ts: '1800000003.000100', text: text));
      expect(m.node.text.text, 'e2e please');
      expect(m.conversationKind, ConversationKind.publicChannel);
      expect(m.forTheAgent, WhetherForTheAgent.mentionsTheAgent);
    }
  });

  test('each Slack channel type is said as its kind of conversation', () {
    final kinds = {
      relay.SlackChannelType.channel: ConversationKind.publicChannel,
      relay.SlackChannelType.group: ConversationKind.privateChannel,
      relay.SlackChannelType.im: ConversationKind.oneToOne,
      relay.SlackChannelType.appHome: ConversationKind.oneToOne,
      relay.SlackChannelType.mpim: ConversationKind.groupChat,
      null: ConversationKind.notKnown,
    };
    for (final MapEntry(key: type, value: kind) in kinds.entries) {
      final m = message(said(ts: '1800000005.000100', channelType: type));
      expect(m.conversationKind, kind, reason: '$type');
    }
  });

  group('whether a message is for our bot', () {
    WhetherForTheAgent forTheAgent(relay.SlackEvent event) =>
        message(event).forTheAgent;

    test('every message in a DM is', () {
      expect(
        forTheAgent(
          said(
            ts: '1800000004.000100',
            inChannel: dm,
            channelType: relay.SlackChannelType.im,
          ),
        ),
        WhetherForTheAgent.everyMessageHereIsForTheAgent,
      );
    });

    test('a channel message that mentions it anywhere is', () {
      expect(
        forTheAgent(
          said(ts: '1800000005.000100', text: 'staging is up, <@U0BOT> go'),
        ),
        WhetherForTheAgent.mentionsTheAgent,
      );
    });

    test('anything else in a channel is not, a thread reply or a CI post', () {
      for (final m in [
        said(ts: '1800000009.000100', threadTs: '1800000001.000100'),
        said(ts: '1800000010.000100', user: 'U0CI', botId: 'B0CI'),
      ]) {
        expect(forTheAgent(m), WhetherForTheAgent.notForTheAgent);
      }
    });

    test('with no channel type, which may be a DM, it is not known', () {
      expect(
        forTheAgent(said(ts: '1800000011.000100', channelType: null)),
        WhetherForTheAgent.notKnown,
      );
    });

    test('text full of unclosed mentions is read once, not once for each', () {
      const unclosed = '<@$ourBot|';
      final text = unclosed * (1000000 ~/ unclosed.length);
      final took = Stopwatch()..start();
      final whether = forTheAgent(said(ts: '1800000001.000100', text: text));
      took.stop();
      expect(whether, WhetherForTheAgent.notForTheAgent);
      // Milliseconds when read once, minutes when once for each.
      expect(took.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });

  test(
    'a DM, the app\'s Messages tab included, is one address inside none',
    () {
      for (final type in [
        relay.SlackChannelType.im,
        relay.SlackChannelType.appHome,
      ]) {
        final m = message(
          said(ts: '1800000004.000100', inChannel: dm, channelType: type),
        );
        expect(m.addressInExternalSystem.value, 'slack:$dm', reason: '$type');
        expect(m.containingAddress, isNull, reason: '$type');
        expect(postsTo(m), dm, reason: '$type');
      }
    },
  );

  test('a CI bot\'s deploy post is said, by that bot', () {
    final user = message(
      said(ts: '1800000010.000100', user: 'U0CI', botId: 'B0CI'),
    );
    final webhook = message(
      said(
        ts: '1800000011.000100',
        user: null,
        botId: 'B0HOOK',
        subtype: relay.SlackMessageSubtype.botMessage,
      ),
    );
    expect(user.node.author.value, 'slack:workspace/$team/user/U0CI');
    expect(webhook.node.author.value, 'slack:workspace/$team/bot/B0HOOK');
    expect([
      user.byAPerson,
      webhook.byAPerson,
    ], everyElement(WhetherSaidByAPerson.saidByABot));
  });

  test('our bot\'s post, and a bot\'s with no recipient named, are not', () {
    for (final m in [
      said(ts: '1800000012.000100', user: ourBot, botId: 'B0BOT'),
      said(ts: '1800000012.000100', user: ourBot),
      said(
        ts: '1800000013.000100',
        user: 'U0CI',
        botId: 'B0CI',
        deliveredForUser: null,
      ),
    ]) {
      expect(translatedEvent(m), isA<NothingToAdmit>());
    }
  });

  test('a join, a reaction, an edit and a delete are nothing to admit', () {
    for (final event in <relay.SlackEvent>[
      said(
        ts: '1800000006.000100',
        subtype: relay.SlackMessageSubtype.channelJoin,
      ),
      reacted('white_check_mark', '1800000005.000100'),
      relay.SlackMessageEdited(
        workspace: SlackWorkspaceId.parse(team)!,
        channel: SlackChannelId.parse(channel)!,
        threadTs: SlackTs.parse('1800000007.000100')!,
        messageTs: SlackTs.parse('1800000007.000100')!,
        editTs: SlackTs.parse('1800000007.000200')!,
        author: SlackUserId.parse('U0ADA'),
        text: 'deployed checkout-v3 to staging, needs e2e',
        deliveredForUser: SlackUserId.parse(ourBot),
      ),
      relay.SlackMessageDeleted(
        workspace: SlackWorkspaceId.parse(team)!,
        channel: SlackChannelId.parse(channel)!,
        deletedTs: SlackTs.parse('1800000007.000100')!,
        deletionTs: SlackTs.parse('1800000007.000300')!,
        deliveredForUser: SlackUserId.parse(ourBot),
      ),
    ]) {
      expect(translatedEvent(event), isA<NothingToAdmit>());
    }
  });

  test('in an Enterprise Grid org, people are named by the org', () {
    final m = message(said(ts: '1800000009.000100', enterprise: 'E0ORG'));
    expect(m.node.author.value, 'slack:enterprise/E0ORG/user/U0ADA');
  });

  group('a press on an approval card', () {
    final approve = ApprovalCardSecret.parse('a1' * 32)!;
    final refuse = ApprovalCardSecret.parse('b2' * 32)!;
    const cardTs = '1800000009.000900';
    const threadTs = '1800000001.000100';

    /// Slack's payload for a press on [button] of a card in [inChannel] whose
    /// buttons are the block [blockId]. The message names its thread only
    /// when given [namedByMessage], since Slack doesn't say it does.
    Uint8List press(
      SlackCardButton button, {
      String inChannel = channel,
      String blockId = threadTs,
      String? namedByMessage,
      Object? value,
      Map<String, Object?> also = const {},
      Map<String, Object?> payloadAlso = const {},
    }) {
      Map<String, Object?> sent(SlackCardButton b) => {
        'type': 'button',
        'action_id': '${b.actionId}',
        'block_id': blockId,
        'value': b == SlackCardButton.approve ? approve.hex : refuse.hex,
      };
      final payload = {
        'type': 'block_actions',
        'team': {'id': team},
        'user': {'id': 'U0ADA'},
        'channel': {'id': inChannel},
        'container': {
          'type': 'message',
          'message_ts': cardTs,
          'channel_id': inChannel,
        },
        'message': {
          'ts': cardTs,
          'thread_ts': ?namedByMessage,
          'user': ourBot,
          'blocks': [
            {
              'type': 'actions',
              'elements': [for (final b in SlackCardButton.values) sent(b)],
            },
          ],
        },
        'response_url': 'https://hooks.slack.com/actions/T1/2/3',
        'trigger_id': '1.2.3',
        ...payloadAlso,
        'actions': [
          {
            ...sent(button),
            'action_ts': '1800000010.001000',
            'value': ?value,
            ...also,
          },
        ],
      };
      return utf8.encode(
        'payload=${Uri.encodeQueryComponent(jsonEncode(payload))}',
      );
    }

    ShownMessageJudged judged(List<int> bytes) => switch (translated(bytes)) {
      Translated(event: final ShownMessageJudged j) => j,
      final other => fail('not a press: $other'),
    };

    test('names the card, who pressed, the button and its secret\'s hash', () {
      for (final (button, secret, verdict) in [
        (SlackCardButton.approve, approve, isA<ApprovedVerdict>()),
        (SlackCardButton.refuse, refuse, isA<HeldOffVerdict>()),
      ]) {
        final j = judged(press(button));
        expect('${j.to}', cardTs);
        expect(j.from.value, 'slack:workspace/$team/user/U0ADA');
        expect(j.addressedTo?.value, 'slack:workspace/$team/user/$ourBot');
        expect(j.button, button.button);
        expect(j.verdict, verdict);
        expect(j.approvalCardSecretSha256, secret.sha256);
        expect(j.key.value, 'press:$cardTs/1800000010.001000/U0ADA');
      }
    });

    /// A message in [inChannel], of [type], in [thread] when there is one.
    MessageSaid saidIn(String inChannel, String type, {String? thread}) =>
        switch (translated(
          utf8.encode(
            jsonEncode({
              'type': 'event_callback',
              'team_id': team,
              'authorizations': [
                {'user_id': ourBot},
              ],
              'event': {
                'type': 'message',
                'channel': inChannel,
                'channel_type': type,
                'user': 'U0ADA',
                'ts': '1800000002.000200',
                'thread_ts': ?thread,
                'text': 'hi',
              },
            }),
          ),
        )) {
          Translated(event: final MessageSaid m) => m,
          final other => fail('not a message: $other'),
        };

    test('names the address messages in its conversation name', () {
      for (final (what, pressed, said) in [
        (
          'a thread',
          press(SlackCardButton.approve),
          saidIn(channel, 'channel', thread: threadTs),
        ),
        (
          'a DM',
          press(
            SlackCardButton.approve,
            inChannel: 'D0ADA',
            blockId: slackCardBlockIdInDm,
          ),
          saidIn('D0ADA', 'im'),
        ),
        (
          // Slack gives a message with replies its own ts as its thread.
          'a DM where someone replied under the card',
          press(
            SlackCardButton.approve,
            inChannel: 'D0ADA',
            blockId: slackCardBlockIdInDm,
            namedByMessage: cardTs,
          ),
          saidIn('D0ADA', 'im', thread: cardTs),
        ),
      ]) {
        final j = judged(pressed);
        expect(
          j.addressInExternalSystem,
          said.addressInExternalSystem,
          reason: what,
        );
        expect(j.containingAddress, said.containingAddress, reason: what);
        expect(j.postEndpoint, said.postEndpoint, reason: what);
      }
    });

    test('is by the person their messages are by, in an Enterprise Grid', () {
      // The org is where Slack's docs show it: under `authorizations`, or in
      // `context_enterprise_id`, for an event, and in `enterprise` for a press.
      Map<String, Object?> envelope(Map<String, Object?> org) => {
        'type': 'event_callback',
        'team_id': team,
        'event': {
          'type': 'message',
          'channel': channel,
          'channel_type': 'channel',
          'user': 'U0ADA',
          'ts': '1800000002.000200',
          'text': 'hi',
        },
        ...org,
      };
      final pressed = judged(
        press(
          SlackCardButton.approve,
          payloadAlso: {
            'enterprise': {'id': 'E0ORG', 'name': 'Org'},
          },
        ),
      );
      expect(pressed.from.value, 'slack:enterprise/E0ORG/user/U0ADA');
      for (final org in [
        {
          'authorizations': [
            {'enterprise_id': 'E0ORG', 'team_id': team, 'user_id': ourBot},
          ],
        },
        {'context_enterprise_id': 'E0ORG'},
        {
          'context_enterprise_id': 'E0ORG',
          'authorizations': [
            {'enterprise_id': 'E0AWAY', 'team_id': team, 'user_id': ourBot},
          ],
        },
      ]) {
        final said = translated(utf8.encode(jsonEncode(envelope(org))));
        expect(
          ((said as Translated).event as MessageSaid).node.author,
          pressed.from,
        );
      }
    });

    test('is one event however often it is delivered', () {
      Translations of(List<int> bytes) => Translations.one(translated(bytes));
      final bytes = press(SlackCardButton.approve);
      expect(compareEventIdentities(of(bytes), of(bytes)), isEmpty);
    });

    test('with no well-formed secret, or naming no thread, is unusable', () {
      SlackProjecting projecting(List<int> bytes) =>
          switch (readSlackDelivery(Uint8List.fromList(bytes))) {
            SlackDeliveredInteraction(:final interaction) =>
              projectSlackInteraction(interaction),
            final other => fail('not an interaction: $other'),
          };
      for (final bytes in [
        press(SlackCardButton.approve, value: 'yes'),
        press(SlackCardButton.approve, value: 'A1' * 32),
        press(SlackCardButton.approve, also: {'type': 'datepicker'}),
        press(SlackCardButton.approve, also: {'action_ts': ''}),
        // A block_id Slack made up: the press names no thread.
        press(SlackCardButton.approve, blockId: 'Vu3x'),
      ]) {
        expect(projecting(bytes), isA<SlackCardPressUnusable>());
      }
    });

    test('on any other button is nothing to admit', () {
      expect(
        translated(press(SlackCardButton.approve, also: {'action_id': 'x'})),
        isA<NothingToAdmit>(),
      );
    });
  });
}
