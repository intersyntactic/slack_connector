import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_node_vocabulary/testing.dart' show fixtureEntryId;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:test/test.dart';

/// What Slack is sent for a notice, written by the code the flight director's
/// grant writes it with.
void main() {
  final inThread = slackPostEndpoint(
    SlackChannelId.parse('C0DEPLOYS')!,
    thread: SlackTs.parse('1800000001.000100'),
  );
  final inDm = slackPostEndpoint(SlackChannelId.parse('D0ADA')!);

  JsonObject? written(
    String sentence, {
    SlackNoticeShape shape = SlackNoticeShape.thread,
    PostEndpoint? to,
    TurnAfterRefusal turn = TurnAfterRefusal.goesOn,
  }) => shape.shape.message(
    to: to ?? inThread,
    trajectory: TrajectoryId.startedBy(fixtureEntryId('seed')),
    notice: RefusalNotice(sentence: PostText.parse(sentence)!, turn: turn),
  );

  Map<String, Object?> context(String text) => {
    'type': 'context',
    'elements': [
      {'type': 'plain_text', 'text': text, 'emoji': false},
    ],
  };

  test('a notice in a thread: the sentence in one grey block', () {
    expect(written('That post was refused'), {
      'channel': 'C0DEPLOYS',
      'thread_ts': '1800000001.000100',
      'unfurl_links': false,
      'unfurl_media': false,
      'blocks': [context('That post was refused')],
    });
  });

  test('a notice in a DM names no thread', () {
    expect(written('No', shape: SlackNoticeShape.directMessage, to: inDm), {
      'channel': 'D0ADA',
      'unfurl_links': false,
      'unfurl_media': false,
      'blocks': [context('No')],
    });
    expect(written('No', to: inDm), isNull);
  });

  test('it looks the same whatever the refusal leaves of the turn', () {
    for (final turn in TurnAfterRefusal.values) {
      expect(written('No', turn: turn), written('No'));
    }
  });

  test('Slack reads none of the sentence as markup', () {
    expect(written('<!here> :x:')!.objects('blocks'), [
      context('<\u200b!\u200bhere>\u200b :\u200bx:\u200b'),
    ]);
  });

  test('a sentence is whole or not written at all', () {
    expect(written('x' * slackNoticeMaxLength), isNotNull);
    expect(written('x' * (slackNoticeMaxLength + 1)), isNull);
  });
}
