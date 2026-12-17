import 'dart:convert';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show encodePostEndpoint;
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart'
    show SlackChannelId, SlackTs, slackPostEndpoint;
import 'package:test/test.dart';

import '../bin/slack_post_drawing.dart' as program;

const trajectory =
    '0101010101010101010101010101010101010101010101010101010101010101';

/// slack-post-drawing's contract with the loop that runs it: the text of
/// each message it prints for a post.
void main() {
  final inThread = jsonEncode(
    encodePostEndpoint(
      slackPostEndpoint(
        SlackChannelId.parse('C0DEPLOYS')!,
        thread: SlackTs.parse('1800000001.000100'),
      ),
    ),
  );

  Future<(int, String, String)> draw(String text, {String? endpoint}) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await program.run(
      ['--post-endpoint', endpoint ?? inThread, '--trajectory', trajectory],
      input: Stream.value(utf8.encode(text)),
      out: out,
      err: err,
    );
    return (code, out.toString(), err.toString());
  }

  test('it prints the post as the text of each message, escaped', () async {
    final (code, out, err) = await draw('step 2: <!here> did the email come?');
    expect((code, err), (0, ''));
    expect(jsonDecode(out), ['step 2: &lt;!here&gt; did the email come?']);
  });

  test('a post endpoint that is not Slack\'s is a usage error', () async {
    final teams = jsonEncode({
      'case': 'under-web-address',
      'addressPrefix': {
        'origin': 'https://smba.trafficmanager.net',
        'pathPrefix': '/amer/v3/conversations/a/',
      },
    });
    final (code, out, err) = await draw('hi', endpoint: teams);
    expect((code, out), (64, ''));
    expect(err, contains('is not a Slack conversation'));
  });

  test('no text to say is refused, printing nothing', () async {
    final (code, out, _) = await draw('   ');
    expect((code, out), (65, ''));
  });
}
