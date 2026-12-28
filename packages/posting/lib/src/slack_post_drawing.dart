import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToDrawingRequest,
        ApprovalCardContent,
        ApprovedText,
        CardSecretNode,
        DrawnPost,
        drawFromShape,
        EscapeTableName,
        PostContent,
        PostEndpoint,
        PostShape,
        PostText,
        RefusedToDraw,
        textSlotSources,
        TextSource,
        WhyNotDrawn;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';

/// The bodies of the `chat.postMessage` requests that post [content] to
/// [to] under [shape], for the [drawingRequest] in [trajectory]; or
/// a refusal when [shape] is none of [SlackPostShape]'s for [to]'s pins
/// (`unknownShape`), or the post would take more than
/// [slackMaxMessagesPerPost] messages (`tooLong`).
///
/// Each body is [drawFromShape]'s: the shape's template filled in with
/// [to]'s pins, one piece of text, and the shape's literals. Each of
/// [textSlotSources] (the text and the footer apart, or joined when the
/// shape has a footer join) is escaped (`&`, `<`, `>`), so a post never
/// mentions anyone or the channel, and split into pieces of at most
/// [slackMaxTextLength] code units, at a line break where there is one,
/// then a space, and never inside an escape or a character. A piece that is blank, as [PostText.parse] means it, is not sent,
/// so the only text lost is text nobody can see.
///
/// An approval card is drawn only under one of [SlackApprovalCardShape]'s,
/// in one message with each text whole; it is refused `tooLong` when a text,
/// escaped, passes its limit in [slackCardMaxLengths]. Each button holds a
/// mark, which the grant replaces with that button's secret.
AnswerToDrawingRequest drawSlackPost({
  required TrajectoryId trajectory,
  required EntryId drawingRequest,
  required PostShape shape,
  required PostEndpoint to,
  required ApprovedText content,
}) {
  RefusedToDraw refused(WhyNotDrawn why) => RefusedToDraw(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    why: why,
  );

  final isSlacks = switch (content) {
    PostContent() => SlackPostShape.of(shape) != null,
    ApprovalCardContent() => SlackApprovalCardShape.of(shape) != null,
  };
  if (!isSlacks ||
      to.platform != shape.platform ||
      !shape.admitsPins(to.pinMap)) {
    return refused(WhyNotDrawn.unknownShape);
  }
  final bodies = switch (content) {
    PostContent() => _messages(trajectory, shape, to, content),
    ApprovalCardContent() => _card(shape, to, content),
  };
  if (bodies == null) return refused(WhyNotDrawn.tooLong);
  return DrawnPost.of(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    bodies: bodies,
  )!; // a card is one body, and post text leaves at least one piece
}

/// [content]'s messages; null when there would be more than
/// [slackMaxMessagesPerPost].
List<JsonObject>? _messages(
  TrajectoryId trajectory,
  PostShape shape,
  PostEndpoint to,
  PostContent content,
) {
  final pieces = [
    // Never null: a post's content always has post text.
    for (final source in textSlotSources(shape, content, TextSource.post)!)
      ..._split(_escaped(source)),
  ];
  if (pieces.length > slackMaxMessagesPerPost) return null;
  return [
    for (final piece in pieces)
      drawFromShape(
        shape: shape,
        to: to,
        trajectory: trajectory,
        text: PostText.parse(_unescaped(piece))!, // _split keeps no blank
      )!, // the shape admits [to], and a piece fits its slot
  ];
}

/// [content]'s one message; null when a text is longer than its slot.
List<JsonObject>? _card(
  PostShape shape,
  PostEndpoint to,
  ApprovalCardContent content,
) {
  String? shown(TextSource source, String table, int maxLength) {
    final text = shape.escapeTables[EscapeTableName.parse(table)!]!
        .escape(textSlotSources(shape, content, source)!.single)
        .text; // a card shape holds both tables, and a card every source
    return text.length > maxLength ? null : text;
  }

  final whatItDoes = shown(
    TextSource.whatItDoes,
    slackCardExactTable,
    slackCardMaxLengths.whatItDoes,
  );
  final change = shown(
    TextSource.change,
    slackCardExactTable,
    slackCardMaxLengths.change,
  );
  final why = shown(
    TextSource.why,
    slackCardReasonTable,
    slackCardMaxLengths.why,
  );
  if (whatItDoes == null || change == null || why == null) return null;
  return [
    JsonObject.of({
      for (final MapEntry(:key, :value) in to.pinMap.entries) key.value: value,
      'text': slackCardNotification,
      'unfurl_links': false,
      'unfurl_media': false,
      'blocks': [
        _heading(slackCardHeadings.whatItDoes),
        _section(whatItDoes),
        _heading(slackCardHeadings.change),
        _section(change),
        _heading(slackCardHeadings.why),
        _quote(why),
        {
          'type': 'actions',
          'block_id': to.pinMap[slackThreadPin] ?? slackCardBlockIdInDm,
          'elements': [
            for (final b in SlackCardButton.values)
              {
                'type': 'button',
                'action_id': '${b.actionId}',
                'text': _plainText(b.label),
                'value': CardSecretNode(b.button).mark,
              },
          ],
        },
      ],
    }),
  ];
}

Map<String, Object?> _plainText(String text) => {
  'type': 'plain_text',
  'text': text,
  'emoji': false,
};

Map<String, Object?> _heading(String text) => {
  'type': 'header',
  'text': _plainText(text),
};

Map<String, Object?> _section(String text) => {
  'type': 'section',
  'text': _plainText(text),
  'expand': true,
};

Map<String, Object?> _quote(String text) => {
  'type': 'rich_text',
  'elements': [
    {
      'type': 'rich_text_quote',
      'elements': [
        {'type': 'text', 'text': text},
      ],
    },
  ],
};

/// [text] with Slack's three control characters escaped.
String _escaped(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// [escaped] as the text it was escaped from. Exact for a piece of
/// [_escaped] text, which a split never cuts inside an escape.
String _unescaped(String escaped) =>
    escaped.replaceAllMapped(_escape, (m) => _escapedFrom[m[0]]!);

/// Each of Slack's escapes and the character it stands for.
const _escapedFrom = {'&amp;': '&', '&lt;': '<', '&gt;': '>'};

final _escape = RegExp('&amp;|&lt;|&gt;');

/// [text] in pieces of at most [slackMaxTextLength] code units, none of
/// them blank as [PostText.parse] means it.
List<String> _split(String text) {
  const piece = slackMaxTextLength;
  final pieces = <String>[];
  // An index into [text], so no piece copies all the text after it.
  var start = 0;
  while (text.length - start > piece) {
    final head = text.substring(start, start + piece);
    final cut = _cutIn(head);
    pieces.add(head.substring(0, cut));
    start += cut;
    if (text.startsWith('\n', start)) start += 1;
  }
  pieces.add(text.substring(start));
  return [
    for (final p in pieces)
      if (PostText.parse(p) != null) p,
  ];
}

/// Where to end a piece that starts as [head], [slackMaxTextLength] code
/// units with more text after them.
int _cutIn(String head) {
  const half = slackMaxTextLength ~/ 2;
  var cut = head.lastIndexOf('\n');
  if (cut < half) cut = head.lastIndexOf(' ');
  if (cut < half) cut = head.length;
  // Not inside an escape such as `&amp;`.
  final amp = head.lastIndexOf('&', cut - 1);
  if (amp >= 0 && amp > cut - 5 && !head.substring(amp, cut).contains(';')) {
    cut = amp;
  }
  // Not between the two halves of a surrogate pair.
  final before = head.codeUnitAt(cut - 1);
  if (before >= 0xD800 && before <= 0xDBFF) cut -= 1;
  return cut;
}
