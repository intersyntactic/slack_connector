import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        PostEndpoint,
        ReceivedText,
        ServerAssignedMessageId,
        UserSaid;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show ActorId;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';

import 'slack_event.dart' as relay;
import 'slack_projection.dart';

/// The source Slack deliveries are recorded as: kind `slack-event`, on
/// [slackPlatform].
final slackEventSource = RelayedEventSource.of(slackPlatform);

/// The Slack relay's translator: what each delivery is, in the docking
/// station's terms, from that delivery alone. It describes and decides
/// nothing.
///
/// - A message from a person, or from a bot that isn't ours, such as CI
///   posting a deploy, is [MessageSaid], with the [ConversationKind] of the
///   conversation it was said in, whether it is for our bot, and whether a
///   person or a bot said it. A mention
///   arrives twice, as `app_mention` and as `message`; only the `message`
///   is admitted, since `app_mention` names no channel type and so no kind.
/// - A message from our own bot, the user Slack delivered the event for, is
///   [NothingToAdmit]. So is a bot's message when Slack named no user it was
///   delivered for: it may be ours, and admitting our own posts would feed
///   the agent its own words.
/// - A press on an approval card's Approve or Refuse is a
///   [ShownMessageJudged] naming the card by its `ts`, at the address
///   messages in its conversation name.
/// - A reaction, an edit, a delete, a slash command and any other
///   interaction are [NothingToAdmit]. Whether a reaction is on a message our bot posted
///   can't be told from the reaction's own delivery.
///
/// Addresses: in a channel or a group DM each thread is its own address,
/// `slack:<channel>/<thread ts>`, sitting inside the channel's,
/// `slack:<channel>`. A DM with one person is one address, `slack:<channel>`,
/// inside none. Channel ids are global in Slack, so no workspace is in an
/// address.
///
/// Posts go to [slackPostEndpoint]: the event's channel, and its thread,
/// which for a top-level message is the message itself. A DM with one person
/// has no thread.
final class SlackEventTranslator implements TranslatesRelayedEvents {
  const SlackEventTranslator();

  @override
  RelayedEventSource get source => slackEventSource;

  /// [Unreadable] for bytes that aren't a [SlackProjection] the relay
  /// records, one of Slack's own bodies among them.
  @override
  Translations translate(RelayedEvent event) {
    final SlackProjection recorded;
    try {
      recorded = SlackProjection.decode(event.bytes);
    } on FormatException {
      return Translations.one(const Unreadable());
    }
    final read = switch (recorded) {
      SlackProjectedMessage(:final message) => _messageSaid(message),
      SlackCardPress() => _pressed(recorded),
      SlackNothingRead() => null,
    };
    // An id too long for the vocabulary is nothing to admit either.
    return Translations.one(
      read == null ? const NothingToAdmit() : Translated(read),
    );
  }

  static ShownMessageJudged? _pressed(SlackCardPress p) {
    ActorId? actor(SlackUserId user) =>
        _actor(p.workspace, p.enterprise, SlackUserMember(user));
    if ((
          _SlackPlace.of(p.channel, thread: p.threadTs),
          EventKey.parse(
            'press:${SlackIdSegment.ofTs(p.cardTs)}'
            '/${SlackIdSegment.ofTs(p.actionTs)}'
            '/${SlackIdSegment.ofUser(p.user)}',
          ),
          actor(p.user),
          ServerAssignedMessageId.parse('${p.cardTs}'),
        )
        case (final place?, final key?, final from?, final card?)) {
      return ShownMessageJudged(
        addressInExternalSystem: place.address,
        containingAddress: place.containing,
        addressedTo: switch (p.cardAuthor) {
          final bot? => actor(bot),
          null => null,
        },
        postEndpoint: place.posts,
        from: from,
        key: key,
        to: card,
        button: p.button.button,
        approvalCardSecretSha256: p.secretSha256,
      );
    }
    return null;
  }

  /// What [m] says was said; null when it is nothing to admit.
  static MessageSaid? _messageSaid(relay.SlackMessage m) {
    final bot = m.deliveredForUser;
    final addressedTo = bot == null ? null : _actorIn(m, SlackUserMember(bot));
    if (bot != null && addressedTo == null) return null;
    final sender = _senderNotOurs(m);
    final ts = m.eventTs;
    if (sender == null || ts == null || !_isSaid(m.subtype)) return null;
    final text = _withoutMentionOf(bot, m.text ?? '');
    if (text.isEmpty) return null;
    if ((
          _SlackPlace.ofMessage(m),
          EventKey.parse('message:${SlackIdSegment.ofTs(ts)}'),
          _actorIn(m, sender),
          slackSourceMessageId(m.channel, ts),
        )
        case (final place?, final key?, final author?, final source?)) {
      return MessageSaid(
        addressInExternalSystem: place.address,
        containingAddress: place.containing,
        addressedTo: addressedTo,
        postEndpoint: place.posts,
        conversationKind: _kindOf(m.channelType),
        forTheAgent: _whetherForTheAgent(m),
        byAPerson: _whetherSaidByAPerson(m),
        key: key,
        node: UserSaid(
          author: author,
          source: source,
          text: ReceivedText.withBadCharactersReplaced(text),
        ),
      );
    }
    return null;
  }

  /// Who sent [m], by the id they're named by; null when that is our own
  /// bot, a bot that may be ours, or no one.
  static SlackMember? _senderNotOurs(relay.SlackMessage m) {
    final (user, bot, ours) = (m.user, m.botId, m.deliveredForUser);
    // Before the bot id: our bot's post is ours whether Slack sent one.
    if (ours != null && user == ours) return null;
    if (bot != null && ours == null) return null;
    if (user != null) return SlackUserMember(user);
    // A webhook post names no user; its bot id is all there is.
    return bot == null ? null : SlackBotMember(bot);
  }

  /// Slack's own flag: a `bot_id`, or the `bot_message` subtype, is a bot.
  /// A message with neither names a user, since one with no user and no
  /// bot id has no sender and is never admitted.
  static WhetherSaidByAPerson _whetherSaidByAPerson(relay.SlackMessage m) =>
      m.botId != null || m.subtype == relay.SlackMessageSubtype.botMessage
      ? WhetherSaidByAPerson.saidByABot
      : WhetherSaidByAPerson.saidByAPerson;

  /// Whether [m] is for our bot. Slack delivers every message in a
  /// conversation the bot is in, so outside a DM it is for the bot only when
  /// it mentions it anywhere in its text. Not known when the channel type
  /// isn't, since it may be a DM, or when Slack named no bot to look for a
  /// mention of.
  static WhetherForTheAgent _whetherForTheAgent(relay.SlackMessage m) {
    if (_kindOf(m.channelType) == ConversationKind.oneToOne) {
      return WhetherForTheAgent.everyMessageHereIsForTheAgent;
    }
    if (m.deliveredForUser case final bot?
        when RegExp(_mentionOf(bot)).hasMatch(m.text ?? '')) {
      return WhetherForTheAgent.mentionsTheAgent;
    }
    if (m.channelType == null || m.deliveredForUser == null) {
      return WhetherForTheAgent.notKnown;
    }
    return WhetherForTheAgent.notForTheAgent;
  }

  /// A pattern for a mention of [bot], `<@U…>` or `<@U…|name>`. The name
  /// stops at a `<`, so a search of text full of unclosed mentions reads it
  /// once, not once for each.
  static String _mentionOf(SlackUserId bot) =>
      '<@${RegExp.escape('$bot')}(\\|[^<>]*)?>';

  /// The kind of conversation Slack's channel type names; [type] is null
  /// for one the relay doesn't name.
  static ConversationKind _kindOf(relay.SlackChannelType? type) =>
      switch (type) {
        relay.SlackChannelType.channel => ConversationKind.publicChannel,
        relay.SlackChannelType.group => ConversationKind.privateChannel,
        // The app's Messages tab is a DM between one person and our bot.
        relay.SlackChannelType.im ||
        relay.SlackChannelType.appHome => ConversationKind.oneToOne,
        relay.SlackChannelType.mpim => ConversationKind.groupChat,
        null => ConversationKind.notKnown,
      };

  /// A plain message, a `/me`, a thread reply also sent to the channel, a
  /// message with a file, or a bot's post: something said. A join and the
  /// rest are not; edits and deletes are events of their own. Every case is
  /// named, so a subtype the relay adds fails to compile here rather than go
  /// quietly unsaid.
  static bool _isSaid(relay.SlackMessageSubtype? subtype) => switch (subtype) {
    null ||
    relay.SlackMessageSubtype.meMessage ||
    relay.SlackMessageSubtype.threadBroadcast ||
    relay.SlackMessageSubtype.fileShare ||
    relay.SlackMessageSubtype.botMessage => true,
    relay.SlackMessageSubtype.messageReplied ||
    relay.SlackMessageSubtype.channelJoin ||
    relay.SlackMessageSubtype.channelLeave ||
    relay.SlackMessageSubtype.channelTopic ||
    relay.SlackMessageSubtype.channelPurpose ||
    relay.SlackMessageSubtype.channelName ||
    relay.SlackMessageSubtype.channelArchive ||
    relay.SlackMessageSubtype.channelUnarchive ||
    relay.SlackMessageSubtype.channelConvertToPrivate ||
    relay.SlackMessageSubtype.channelConvertToPublic ||
    relay.SlackMessageSubtype.channelPostingPermissions ||
    relay.SlackMessageSubtype.groupJoin ||
    relay.SlackMessageSubtype.groupLeave ||
    relay.SlackMessageSubtype.groupTopic ||
    relay.SlackMessageSubtype.groupPurpose ||
    relay.SlackMessageSubtype.groupName ||
    relay.SlackMessageSubtype.groupArchive ||
    relay.SlackMessageSubtype.groupUnarchive ||
    relay.SlackMessageSubtype.pinnedItem ||
    relay.SlackMessageSubtype.unpinnedItem ||
    relay.SlackMessageSubtype.reminderAdd ||
    relay.SlackMessageSubtype.ekmAccessDenied ||
    relay.SlackMessageSubtype.assistantAppThread ||
    relay.SlackMessageSubtype.huddleThread ||
    relay.SlackMessageSubtype.unnamed => false,
  };

  static ActorId? _actorIn(relay.SlackEvent event, SlackMember member) =>
      _actor(event.workspace, event.enterprise, member);

  /// [member] in [workspace], or its Enterprise Grid org when it has one;
  /// null when the actor id grammar refuses it.
  static ActorId? _actor(
    SlackWorkspaceId workspace,
    SlackEnterpriseId? enterprise,
    SlackMember member,
  ) => switch (enterprise) {
    final org? => SlackActorId.forGrid(enterpriseId: org, member: member),
    null => SlackActorId.forWorkspace(workspaceId: workspace, member: member),
  };

  /// [text] without [bot]'s mention at its start. Anyone else's mention
  /// stays: it says who the message is for.
  static String _withoutMentionOf(SlackUserId? bot, String text) =>
      switch (bot) {
        final bot? => text.replaceFirst(
          RegExp('^\\s*${_mentionOf(bot)}\\s*'),
          '',
        ),
        null => text,
      }.trim();
}

/// Where a message sits: its address, the one that address sits in, and
/// where a post in answer to it goes.
final class _SlackPlace {
  const _SlackPlace(this.address, this.containing, this.posts);

  final AddressInExternalSystem address;
  final AddressInExternalSystem? containing;
  final PostEndpoint posts;

  /// A DM with one person, the app's Messages tab included, is one address,
  /// whatever thread [m] is in; anywhere else, a group DM included, each
  /// thread is one, inside its channel.
  static _SlackPlace? ofMessage(relay.SlackMessage m) =>
      switch (m.channelType) {
        relay.SlackChannelType.im ||
        relay.SlackChannelType.appHome => of(m.channel, thread: null),
        relay.SlackChannelType.channel ||
        relay.SlackChannelType.group ||
        relay.SlackChannelType.mpim ||
        null => of(m.channel, thread: m.threadTs),
      };

  /// [thread] in [channel], or [channel] itself, a DM, with no [thread].
  /// Null when the address grammar refuses an address.
  static _SlackPlace? of(SlackChannelId channel, {required SlackTs? thread}) {
    final channelSegment = SlackIdSegment.ofChannel(channel);
    final channelAddress = _address([channelSegment]);
    if (channelAddress == null) return null;
    final posts = slackPostEndpoint(channel, thread: thread);
    if (thread == null) return _SlackPlace(channelAddress, null, posts);
    return switch (_address([channelSegment, SlackIdSegment.ofTs(thread)])) {
      final address? => _SlackPlace(address, channelAddress, posts),
      null => null,
    };
  }

  /// `slack:` and [ids], joined by `/`.
  static AddressInExternalSystem? _address(List<SlackIdSegment> ids) =>
      AddressInExternalSystem.parse('slack:${ids.join('/')}');
}
