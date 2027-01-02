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
/// A drawing that takes over 5 seconds is stopped and answered as a refusal.
///
/// Exit: 64 when given an argument; 78 when starting it again would stop it
/// the same way, for a socket not set or a sender table that refuses it; 1
/// when it should be started again. It never exits 0.
library;

import 'dart:io';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AnswerToDrawingRequest;
import 'package:is_flight_director_entries/is_flight_director_entries.dart'
    show DrawingRequest;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show EntryId;
import 'package:is_post_drawing_loop/is_post_drawing_loop.dart'
    show runPostDrawingLoop;
import 'package:is_slack_posting/is_slack_posting.dart' show drawSlackPost;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart'
    show slackPlatform;

Future<void> main(List<String> args) async {
  final code = args.isEmpty
      ? await runPostDrawingLoop(
          program: 'slack-post-drawing',
          platform: slackPlatform,
          draw: answerTo,
          environment: Platform.environment,
          log: stderr.writeln,
        )
      : _usage();
  await stderr.flush();
  // Not exitCode: Dart would run on while anything the loop opened is open.
  exit(code);
}

int _usage() {
  stderr.writeln('usage: slack-post-drawing');
  return 64;
}

/// Top-level, since the loop sends it to an isolate for each request, and a
/// closure could hold something that can't be sent.
AnswerToDrawingRequest answerTo(DrawingRequest request, EntryId id) =>
    drawSlackPost(
      trajectory: request.trajectory,
      drawingRequest: id,
      shape: request.shape,
      to: request.to,
      content: request.content,
    );
