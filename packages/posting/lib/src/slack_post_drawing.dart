import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToDrawingRequest,
        DrawnPost,
        MessageContents,
        OrdinaryPostShape,
        PostContent,
        PostEndpoint,
        PostText,
        RefusedToDraw,
        TooManyMessages,
        UnknownShape,
        WhyNotDrawn,
        withLineFeeds;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';

/// What goes in [slackTextPlace] in each message that posts [content] to [to]
/// under [shape], for the [drawingRequest] in [trajectory]; or a refusal when
/// [shape] is none of [SlackPostShape]'s for [to]'s pins ([UnknownShape]), or
/// when the post would take more messages than it allows ([TooManyMessages]).
///
/// The text, then the footer in a message of its own, are each escaped (`&`,
/// `<`, `>`), so a post never mentions anyone or the channel, and split into
/// pieces of at most [slackMaxTextLength] code units, at a line break where
/// there is one, then a space, and never inside an escape or a character. A
/// piece that is blank, as [PostText.parse] means it, is not sent, so the
/// only text lost is text nobody can see. Each `\r\n` or lone `\r` is sent
/// as `\n`.
///
/// Nothing checks what this gives, so it adds nothing to the agent's words.
AnswerToDrawingRequest drawSlackPost({
  required TrajectoryId trajectory,
  required EntryId drawingRequest,
  required OrdinaryPostShape shape,
  required PostEndpoint to,
  required PostContent content,
}) {
  RefusedToDraw refused(WhyNotDrawn why) => RefusedToDraw(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    why: why,
  );

  if (SlackPostShape.of(shape) == null || !shape.admits(to)) {
    return refused(const UnknownShape());
  }
  final pieces = [
    for (final source in [content.text, ?content.footer])
      ..._split(_escaped(withLineFeeds(source.value))),
  ];
  if (pieces.length > shape.maxRequestsPerPost) {
    // Not null: a shape allows at least one, so this is two or more.
    return refused(TooManyMessages.of(pieces.length)!);
  }
  return DrawnPost.of(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    contents: [
      for (final piece in pieces)
        MessageContents({slackTextPlace: JsonValue.parse(piece)}),
    ],
  )!; // post text leaves at least one piece
}

/// [text] with Slack's three control characters escaped.
String _escaped(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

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
