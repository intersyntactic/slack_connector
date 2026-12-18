/// One post drawn for Slack, as the text of each message that would make
/// it. It sends and proposes nothing itself: the flight director builds each
/// request from the endpoint's pinned fields and one piece.
///
///     slack-post-drawing --post-endpoint JSON --trajectory HEX < text
///
/// reads the post's text, UTF-8, on stdin, and prints the pieces as one
/// JSON array of is_conversation_vocabulary's encodePostText, in posting
/// order, on stdout: [SlackPostRequests]' draw. The post endpoint is the
/// one the logbook recorded for the conversation, as
/// is_conversation_vocabulary's encodePostEndpoint writes it, and must be
/// one of Slack's. No footer is added.
///
/// Exit: 0 printed; 64 usage; 65 stdin not usable, or a post that would
/// take more than [SlackPostRequests.maxMessages] messages. On a nonzero
/// exit nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        PostContent,
        PostText,
        PostsWithPinnedBodyFields,
        decodePostEndpoint,
        encodePostText;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_slack_posting/is_slack_posting.dart' show SlackPostRequests;

const usage =
    'usage: slack-post-drawing --post-endpoint JSON --trajectory HEX < text';

// exitCode, not exit(): the VM then exits after stdout has flushed.
Future<void> main(List<String> args) async =>
    exitCode = await run(args, input: stdin, out: stdout, err: stderr);

/// The program, with its streams given, so a test can stand in for them.
Future<int> run(
  List<String> args, {
  required Stream<List<int>> input,
  required StringSink out,
  required StringSink err,
}) async {
  const known = {'--post-endpoint', '--trajectory'};
  final options = <String, String>{};
  for (var i = 0; i < args.length; i += 2) {
    // wire-ok: command-line flags, read once here.
    if (!known.contains(args[i]) || i + 1 >= args.length) {
      err.writeln(
        'slack-post-drawing: unknown or valueless ${args[i]}\n$usage',
      );
      return 64;
    }
    if (options.containsKey(args[i])) {
      err.writeln('slack-post-drawing: ${args[i]} given twice\n$usage');
      return 64;
    }
    options[args[i]] = args[i + 1];
  }

  const writer = SlackPostRequests();
  final PostsWithPinnedBodyFields to;
  try {
    final endpoint = decodePostEndpoint(
      JsonValue.decode(options['--post-endpoint'] ?? ''),
    );
    if (endpoint is! PostsWithPinnedBodyFields ||
        !writer.addresses.contains((
          origin: endpoint.origin,
          path: endpoint.path,
        ))) {
      err.writeln(
        'slack-post-drawing: --post-endpoint is not a Slack '
        'conversation\n$usage',
      );
      return 64;
    }
    to = endpoint;
  } on FormatException catch (e) {
    err.writeln('slack-post-drawing: --post-endpoint: ${e.message}\n$usage');
    return 64;
  }
  final trajectory = TrajectoryId.parse(options['--trajectory'] ?? '');
  if (trajectory == null) {
    err.writeln(
      'slack-post-drawing: --trajectory is needed, a TrajectoryId in '
      'lower-case hex\n$usage',
    );
    return 64;
  }

  final String raw;
  try {
    raw = await input.transform(const Utf8Decoder()).join();
  } on FormatException {
    err.writeln('slack-post-drawing: stdin is not UTF-8');
    return 65;
  }
  final text = PostText.parse(raw);
  if (text == null) {
    err.writeln('slack-post-drawing: nothing to say on stdin');
    return 65;
  }
  final pieces = writer.draw(to, trajectory, PostContent(text: text));
  if (pieces.isEmpty) {
    err.writeln(
      'slack-post-drawing: the post would take more than '
      '${SlackPostRequests.maxMessages} messages',
    );
    return 65;
  }
  out.write(jsonEncode([for (final p in pieces) encodePostText(p)]));
  return 0;
}
