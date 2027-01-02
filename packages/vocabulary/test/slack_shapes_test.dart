import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:test/test.dart';

/// The names of the places a connector fills in [slackFieldsNeverAPlace], or
/// anywhere inside one, in [shape].
List<PlaceName> placesNotAllowed(PostShape shape) => switch (shape) {
  OrdinaryPostShape(:final body) ||
  LiveTextShape(:final body) => _placesIn(body, isInside: false).toList(),
  // None of these has a place, by type.
  AnsweredCardShape() || ApprovalCardShape() || NoticeShape() => const [],
};

Iterable<PlaceName> _placesIn(
  MessageField<InAPost> field, {
  required bool isInside,
}) sync* {
  switch (field) {
    case PlacePart(:final name) ||
        PlaceThatMayBeLeftOut(place: PlacePart(:final name)):
      if (isInside) yield name;
    case OnLastMessageOnly(:final part):
      yield* _placesIn(part, isInside: isInside);
    case ObjectPart(:final fields):
      for (final MapEntry(:key, :value) in fields.entries) {
        // Slack may match a field whatever its case.
        final never = slackFieldsNeverAPlace.contains(key.toLowerCase());
        yield* _placesIn(value, isInside: isInside || never);
      }
    case ListPart(:final entries):
      for (final entry in entries) {
        switch (entry) {
          case final MessagePart<InAPost> part:
            yield* _placesIn(part, isInside: isInside);
          case EachField<ACardKind>() || ValueInBlocks():
            break; // a card's alone
        }
      }
    case FixedPart() ||
        PinnedPart() ||
        TrajectoryPart() ||
        SentencePart() ||
        WhetherTurnEndsPart() ||
        WhyPart<ACardKind>() ||
        CardResultPart() ||
        ChangedMessagePart() ||
        CardSecretPart() ||
        FieldLabelPart() ||
        FieldValuePart() ||
        TextBlockPart():
      break;
  }
}

void main() {
  test('no shape makes a place of a field that routes a message', () {
    expect(slackShapes, isNotEmpty);
    for (final MapEntry(key: name, value: shape) in slackShapes.entries) {
      expect(placesNotAllowed(shape), isEmpty, reason: name);
    }
  });

  test('the check finds such a place wherever it is', () {
    final slacks = SlackPostShape.thread.shape;
    final place = PlacePart(PlaceName.parse('hole')!, PlaceTakes.json);
    ObjectPart<InAPost> object(Map<String, MessageField<InAPost>> fields) =>
        ObjectPart.of(fields)!;
    List<PlaceName> found(Map<String, MessageField<InAPost>> more) =>
        placesNotAllowed(
          OrdinaryPostShape.of(
            platform: slacks.platform,
            driver: slacks.driver,
            delivery: slacks.delivery,
            body: object({...slacks.body.fields, ...more}),
            maxRequestsPerPost: 1,
          )!,
        );
    for (final field in slackFieldsNeverAPlace) {
      expect(found({field: place}), [place.name], reason: field);
    }
    for (final bad in <Map<String, MessageField<InAPost>>>[
      {'Reply_Broadcast': place},
      {'username': PlaceThatMayBeLeftOut(place)},
      {'metadata': OnLastMessageOnly(place)},
      {
        'blocks': ListPart([
          object({'type': place}),
        ]),
      },
    ]) {
      expect(found(bad), [place.name], reason: '${bad.keys}');
    }
    expect(found({'mrkdwn': place}), isEmpty, reason: 'the control');
  });

  test('every shape has its own name, and survives the logbook\'s JSON', () {
    final exported = {
      for (final s in SlackPostShape.values) s.shape,
      for (final s in SlackApprovalCardShape.values) s.shape,
      for (final s in SlackAnsweredCardShape.values) s.shape,
      for (final s in SlackNoticeShape.values) s.shape,
    };
    expect(slackShapes.values.toSet(), exported);
    expect(slackShapes.length, exported.length);
    for (final shape in slackShapes.values) {
      expect(
        PostShape.fromJson(JsonValue.decode(jsonEncode(shape.toJson()))),
        shape,
      );
    }
  });
}
