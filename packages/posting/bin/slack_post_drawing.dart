/// The program that draws the agent's posts to Slack.
///
///     slack-post-drawing
///
/// It answers each of the flight director's Slack drawing requests in the
/// logbook with `drawSlackPost`, for as long as the logbook is there. Approval
/// cards and notices are not its to draw. It takes no arguments, holds no
/// Slack token and opens nothing but the logbook's two sockets, absolute
/// paths, both required:
///
///     LOGBOOK_READ_SOCKET, LOGBOOK_WRITE_SOCKET
///
/// The sender table must let its user read `drawing-request.slack`, and read
/// and write `answer-to-drawing-request.slack`.
///
/// Exit: 64 when given an argument; 78 when starting it again would stop it
/// the same way, for a socket not set or a sender table that refuses it; 1
/// when it should be started again. It never exits 0.
library;

import 'dart:io';

import 'package:is_post_drawing_loop/is_post_drawing_loop.dart'
    show runPostDrawingLoop;
import 'package:is_slack_posting/is_slack_posting.dart' show drawSlackPost;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart'
    show slackPlatform;

// exitCode, not exit(): the VM then exits after stderr has flushed.
Future<void> main(List<String> args) async => exitCode = await run(
  args,
  environment: Platform.environment,
  log: stderr.writeln,
);

/// The program, with its environment and log given, so a test can run it.
Future<int> run(
  List<String> args, {
  required Map<String, String> environment,
  required void Function(String line) log,
}) async {
  if (args.isNotEmpty) {
    log('usage: slack-post-drawing');
    return 64;
  }
  return runPostDrawingLoop(
    program: 'slack-post-drawing',
    platform: slackPlatform,
    draw: (request, id) => drawSlackPost(
      trajectory: request.trajectory,
      drawingRequest: id,
      shape: request.shape,
      to: request.to,
      content: request.content,
    ),
    environment: environment,
    log: log,
  );
}
