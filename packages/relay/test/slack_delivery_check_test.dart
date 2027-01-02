import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EntryRead, MessageSaid, RelayedTranslation, ShownMessageJudged;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ApprovalCardSecret;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_relay/is_relay.dart';
import 'package:is_slack_relay/is_slack_relay.dart';
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';
import 'package:test/test.dart';

final secret = SlackSigningSecret.parse('correct horse battery staple')!;
const team = 'T123';
final now = DateTime.utc(2026, 11, 24, 12);
final ts = '${now.millisecondsSinceEpoch ~/ 1000}';

SlackDeliveryCheck check() =>
    SlackDeliveryCheck(secret: secret, workspace: workspaceId(team));

Uint8List json(Map<String, Object?> payload) =>
    utf8.encode(jsonEncode(payload));

Uint8List mention({String workspace = team}) => json({
  'type': 'event_callback',
  'team_id': workspace,
  'event': {
    'type': 'app_mention',
    'channel': 'C1',
    'user': 'U1',
    'text': 'deployed, please test',
    'ts': '1700000000.000100',
  },
});

Map<String, String> signed(
  List<int> body, {
  String? timestamp,
  String contentType = 'application/json',
}) {
  final t = timestamp ?? ts;
  return {
    'X-Slack-Request-Timestamp': t,
    'X-Slack-Signature': switch (SlackRequestTimestamp.parse(t)) {
      final parsed? => 'v0=${secret.sign(parsed, body)}',
      // A timestamp the check must refuse before it reads the signature.
      null => 'v0=00',
    },
    'Content-Type': contentType,
  };
}

HeaderCheck<SlackSignedHeaders> headers(Map<String, String> h) =>
    check().checkHeaders(DeliveryHeaders(h), now);

/// The verdict on [body] signed as Slack signs it, through both checks.
ProjectedVerdict verdict(
  Uint8List body, {
  SlackDeliveryCheck? using,
  String contentType = 'application/json',
}) {
  final c = using ?? check();
  return switch (c.checkHeaders(
    DeliveryHeaders(signed(body, contentType: contentType)),
    now,
  )) {
    HeadersVouch(:final vouched) => c.checkBody(vouched, body),
    HeadersRefused(:final reason) => fail('headers refused: $reason'),
  };
}

Matcher refusedHeaders(RefusalStatus status) =>
    isA<HeadersRefused<Object>>().having((r) => r.status, 'status', status);

Matcher refused(RefusalStatus status) =>
    isA<Refuse>().having((r) => r.status, 'status', status);

SlackWorkspaceId workspaceId(String s) => SlackWorkspaceId.parse(s)!;

void main() {
  test('sign matches an HMAC-SHA256 computed elsewhere', () {
    // From: printf 'v0:1531420618:<body>' | openssl dgst -sha256 -hmac <secret>
    expect(
      SlackSigningSecret.parse('test-signing-secret')!.sign(
        SlackRequestTimestamp.parse('1531420618')!,
        utf8.encode('team_id=T1&text=caf%C3%A9 {"a":1}'),
      ),
      '0a784c6febdd31d7c51d49461cbd68974b844d307f4cd3a92f788afed5a2b5cf',
    );
  });

  test('an empty signing secret is no secret', () {
    expect(SlackSigningSecret.parse(''), isNull);
  });

  group('headers', () {
    final body = mention();

    test('a signed delivery is vouched for', () {
      expect(headers(signed(body)), isA<HeadersVouch<SlackSignedHeaders>>());
    });

    for (final (name, h) in [
      ('no timestamp', {...signed(body)}..remove('X-Slack-Request-Timestamp')),
      ('a timestamp that is not a number', signed(body, timestamp: 'soon')),
      ('a negative timestamp', signed(body, timestamp: '-1')),
      // Once a RangeError out of DateTime: an Error ends an is_relay server.
      ('a timestamp past year 9999', signed(body, timestamp: '99999999999999')),
      (
        'a timestamp at int64 max',
        signed(body, timestamp: '9223372036854775807'),
      ),
      (
        'a timestamp 6 minutes old',
        signed(body, timestamp: '${int.parse(ts) - 360}'),
      ),
      (
        'a timestamp 6 minutes ahead',
        signed(body, timestamp: '${int.parse(ts) + 360}'),
      ),
      ('no signature', {...signed(body)}..remove('X-Slack-Signature')),
      (
        'a signature without v0=',
        {...signed(body), 'X-Slack-Signature': 'v1=abc'},
      ),
    ]) {
      test('$name is refused 401 before the body', () {
        expect(headers(h), refusedHeaders(RefusalStatus.unauthorized));
      });
    }

    test('a timestamp 4 minutes old is in the window', () {
      expect(
        headers(signed(body, timestamp: '${int.parse(ts) - 240}')),
        isA<HeadersVouch<SlackSignedHeaders>>(),
      );
    });

    test('the content type is not what decides: a rewritten one is taken', () {
      // Outside the signature, so a proxy may change it; the signed bytes say
      // what the body is.
      final form = utf8.encode(
        'team_id=$team&channel_id=C1&user_id=U1&command=%2Fmodel&text=x',
      );
      expect(verdict(form, contentType: 'text/plain'), isA<RecordProjection>());
    });
  });

  group('body', () {
    test('an event from the workspace is recorded', () {
      expect(verdict(mention()), isA<RecordProjection>());
    });

    test('a signature over other bytes is refused 401', () {
      final c = check();
      final body = mention();
      final vouched = (c.checkHeaders(
        DeliveryHeaders(signed(body)),
        now,
      ) as HeadersVouch<SlackSignedHeaders>).vouched;
      expect(
        c.checkBody(vouched, mention(workspace: 'T999')),
        refused(RefusalStatus.unauthorized),
      );
    });

    test('a signature in upper-case hex is the same signature', () {
      final c = check();
      final body = mention();
      final h = signed(body);
      h['X-Slack-Signature'] = h['X-Slack-Signature']!
          .toUpperCase()
          .replaceFirst('V0=', 'v0=');
      final vouched = (c.checkHeaders(
        DeliveryHeaders(h),
        now,
      ) as HeadersVouch<SlackSignedHeaders>).vouched;
      expect(c.checkBody(vouched, body), isA<RecordProjection>());
    });

    test('an event from any other workspace is refused 403', () {
      expect(
        verdict(mention(workspace: 'T999')),
        refused(RefusalStatus.forbidden),
      );
    });

    test('an event type no SlackEvent covers is recorded all the same', () {
      expect(
        verdict(
          json({
            'type': 'event_callback',
            'team_id': team,
            'event': {'type': 'channel_created'},
          }),
        ),
        isA<RecordProjection>(),
      );
    });

    test('but not from another workspace', () {
      expect(
        verdict(
          json({
            'type': 'event_callback',
            'team_id': 'T999',
            'event': {'type': 'channel_created'},
          }),
        ),
        refused(RefusalStatus.forbidden),
      );
    });

    test('a slash command is recorded', () {
      expect(
        verdict(
          utf8.encode(
            'team_id=$team&channel_id=C1&user_id=U1&command=%2Fmodel&text=x',
          ),
          contentType: 'application/x-www-form-urlencoded',
        ),
        isA<RecordProjection>(),
      );
    });

    Uint8List shortcut(String workspace) => utf8.encode(
      'payload=${Uri.encodeQueryComponent(jsonEncode({
        'type': 'message_action',
        'callback_id': 'choose_model',
        'team': {'id': workspace},
        'user': {'id': 'U1'},
        'channel': {'id': 'C1'},
        'message': {'type': 'message', 'ts': '1.1', 'text': 'hi'},
        'response_url': 'https://hooks.slack.com/app/x',
      }))}',
    );

    test('a message shortcut is recorded, answered with an empty 200', () {
      expect(
        verdict(
          shortcut(team),
          contentType: 'application/x-www-form-urlencoded',
        ),
        isA<RecordProjection>().having((r) => r.response, 'response', isNull),
      );
    });

    test('but not from another workspace', () {
      expect(
        verdict(
          shortcut('T999'),
          contentType: 'application/x-www-form-urlencoded',
        ),
        isA<Refuse>().having(
          (r) => r.status,
          'status',
          RefusalStatus.forbidden,
        ),
      );
    });

    test('url_verification is recorded, answered with its challenge', () {
      final v = verdict(json({'type': 'url_verification', 'challenge': 'xyz'}));
      expect(
        v,
        isA<RecordProjection>().having(
          (r) => r.response,
          'response',
          JsonObject.of({'challenge': 'xyz'}),
        ),
      );
    });

    test('signed bytes that are no delivery are refused 400', () {
      expect(
        verdict(utf8.encode('{"type":')),
        refused(RefusalStatus.badRequest),
      );
      expect(
        verdict(
          utf8.encode('team_id=%zz'),
          contentType: 'application/x-www-form-urlencoded',
        ),
        refused(RefusalStatus.badRequest),
      );
    });
  });

  group('through a RelayServer', () {
    late _FakeLogbook logbook;
    late Uri url;
    late Directory rawRoot;
    late KeepsRawDeliveries raw;
    late List<String> logged;

    setUp(() async {
      logbook = await _FakeLogbook.start();
      logged = [];
      rawRoot = await Directory.systemTemp.createTemp('slack_relay_raw');
      addTearDown(() => rawRoot.delete(recursive: true));
      await Process.run('chmod', ['700', rawRoot.path]);
      raw = switch (RawDeliveriesInDayFolders.open(rawRoot, log: (_) {})) {
        Opened(:final store) => store,
        RootRefused(:final reason) => fail(reason.why),
      };
      final relay = slackRelayServer(
        check: check(),
        logbook: logbook.socket,
        rawDeliveries: raw,
        log: logged.add,
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      addTearDown(logbook.stop);
      relay.serve(server).ignore();
      url = Uri.parse('http://127.0.0.1:${server.port}${slackRelayPath.value}');
    });

    Future<(int, String, String?)> postReadingNoRetry(
      Uint8List body,
      Map<String, String> h, {
      bool declareLength = true,
    }) async {
      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.postUrl(url);
      h.forEach(req.headers.set);
      if (declareLength) {
        req.contentLength = body.length;
      } else {
        req.headers.chunkedTransferEncoding = true;
      }
      req.add(body);
      final res = await req.close();
      return (
        res.statusCode,
        await res.transform(utf8.decoder).join(),
        res.headers.value('x-slack-no-retry'),
      );
    }

    Future<(int, String)> post(Uint8List body, Map<String, String> h) async {
      final (status, response, _) = await postReadingNoRetry(body, h);
      return (status, response);
    }

    /// The one entry the relay wrote, read back.
    RelayedTranslation recorded() {
      final (kind, entry) = _FakeLogbook.parse(logbook.requests.single);
      expect(kind.name, 'slack-event');
      return switch (RelayedTranslation.read(ObjectId.of(entry), kind, entry)) {
        EntryRead(:final value) => value,
        final other => fail('the entry does not read back: $other'),
      };
    }

    test('an app_mention with nothing to admit is answered and records '
        'nothing', () async {
      final body = mention();
      final (status, _) = await post(body, signed(body, timestamp: _nowTs()));
      expect(status, 200);
      expect(logbook.requests, isEmpty);
    });

    test('a message is recorded with what it says, a character no JSON can '
        'hold replaced there, named by its bytes\' sha256', () async {
      final body = utf8.encode(
        '{"type":"event_callback","team_id":"$team",'
        '"authorizations":[{"user_id":"U0BOT"}],'
        '"event":{"type":"message","channel":"C1","channel_type":"channel",'
        r'"user":"U1","ts":"1700000000.000100","text":"a\ud800b"}}',
      );
      final (status, _) = await post(body, signed(body, timestamp: _nowTs()));
      expect(status, 200);
      final entry = recorded();
      expect((entry.event as MessageSaid).node.text.text, 'a�b');
      final kept = [
        for (final f in rawRoot.listSync(recursive: true))
          if (f is File) f,
      ];
      expect(kept.single.path, endsWith('${entry.relayedEventBytesSha256}'));
      // What is kept is what the translator read, so it can be checked again.
      expect(
        SlackProjection.decode(kept.single.readAsBytesSync()),
        isA<SlackProjectedMessage>().having(
          (p) => p.message.text,
          'text',
          'a\ufffdb',
        ),
      );
    });

    test(
      'url_verification answers its challenge and records nothing',
      () async {
        final body = json({'type': 'url_verification', 'challenge': 'xyz'});
        final (status, response) = await post(
          body,
          signed(body, timestamp: _nowTs()),
        );
        expect(status, 200);
        expect(jsonDecode(response), {'challenge': 'xyz'});
        expect(logbook.requests, isEmpty);
      },
    );

    group('an approval card\'s secrets', () {
      final approve = ApprovalCardSecret.parse('a1' * 32)!;
      final refuse = ApprovalCardSecret.parse('b2' * 32)!;
      Map<String, Object?> button(SlackCardButton b, ApprovalCardSecret s) => {
        'type': 'button',
        'action_id': '${b.actionId}',
        'block_id': '1.1',
        'value': s.hex,
      };
      final blocks = [
        {
          'type': 'actions',
          'elements': [
            button(SlackCardButton.approve, approve),
            button(SlackCardButton.refuse, refuse),
          ],
        },
      ];
      Uint8List press({String? value}) => utf8.encode(
        'payload=${Uri.encodeQueryComponent(jsonEncode({
          'type': 'block_actions',
          'team': {'id': team},
          'user': {'id': 'U1'},
          'channel': {'id': 'C1'},
          'container': {'type': 'message', 'message_ts': '2.2'},
          'message': {'ts': '2.2', 'blocks': blocks},
          'response_url': 'https://hooks.slack.com/actions/T1/2/3',
          'actions': [
            {...button(SlackCardButton.refuse, refuse), 'action_ts': '3.3', 'value': ?value},
          ],
        }))}',
      );

      List<File> kept() => [
        for (final f in rawRoot.listSync(recursive: true))
          if (f is File) f,
      ];

      /// Everything the relay wrote or logged, as text.
      String everythingWritten() => [
        for (final r in logbook.requests) utf8.decode(r, allowMalformed: true),
        for (final f in kept()) f.readAsStringSync(),
        ...logged,
      ].join('\n');

      test('of a press reach the logbook only as a hash', () async {
        final body = press();
        final (status, _) = await post(body, signed(body, timestamp: _nowTs()));
        expect(status, 200);
        final judged = recorded().event as ShownMessageJudged;
        expect(judged.approvalCardSecretSha256, refuse.sha256);
        final written = everythingWritten();
        // The controls: a value written to either place would be found.
        expect(
          utf8.decode(logbook.requests.single, allowMalformed: true),
          contains(refuse.sha256.hex),
        );
        expect(kept().single.readAsStringSync(), contains(refuse.sha256.hex));
        expect(written, isNot(contains(refuse.hex)));
        expect(written, isNot(contains(approve.hex)));
        expect(written, isNot(contains('hooks.slack.com')));
      });

      test('of the bot\'s own card, sent back as a message, reach '
          'nothing', () async {
        final body = json({
          'type': 'event_callback',
          'team_id': team,
          'authorizations': [
            {'user_id': 'U0BOT'},
          ],
          'event': {
            'type': 'message',
            'channel': 'C1',
            'channel_type': 'channel',
            'user': 'U0BOT',
            'bot_id': 'B1',
            'ts': '2.2',
            'thread_ts': '1.1',
            'text': slackCardNotification,
            'blocks': blocks,
          },
        });
        final (status, _) = await post(body, signed(body, timestamp: _nowTs()));
        expect(status, 200);
        final written = everythingWritten();
        expect(written, contains(slackCardNotification), reason: 'the control');
        expect(written, isNot(contains(approve.hex)));
        expect(written, isNot(contains(refuse.hex)));
      });

      test('of a card that changed once answered reach nothing', () async {
        final body = json({
          'type': 'event_callback',
          'team_id': team,
          'authorizations': [
            {'user_id': 'U0BOT'},
          ],
          'event': {
            'type': 'message',
            'subtype': 'message_changed',
            'channel': 'C1',
            'channel_type': 'channel',
            'ts': '4.4',
            'message': {
              'type': 'message',
              'user': 'U0BOT',
              'bot_id': 'B1',
              'ts': '2.2',
              'thread_ts': '1.1',
              'text': slackAnsweredCardNotification,
            },
            'previous_message': {
              'type': 'message',
              'user': 'U0BOT',
              'bot_id': 'B1',
              'ts': '2.2',
              'thread_ts': '1.1',
              'text': slackCardNotification,
              'blocks': blocks,
            },
          },
        });
        expect(utf8.decode(body), contains(approve.hex), reason: 'the control');
        final (status, _) = await post(body, signed(body, timestamp: _nowTs()));
        expect(status, 200);
        expect(logbook.requests, isEmpty);
        final written = everythingWritten();
        expect(written, isNot(contains(approve.hex)));
        expect(written, isNot(contains(refuse.hex)));
      });

      test('when not well formed are refused 400, and never logged', () async {
        final value = 'C3' * 32;
        final body = press(value: value);
        final (status, _) = await post(body, signed(body, timestamp: _nowTs()));
        expect(status, 400);
        expect(logbook.requests, isEmpty);
        final written = everythingWritten();
        expect(written, contains('no well-formed secret'));
        expect(written, isNot(contains(value)));
      });
    });

    test('each relay has its own write-rate bound', () async {
      final other = slackRelayServer(
        check: check(),
        logbook: logbook.socket,
        rawDeliveries: raw,
        log: (_) {},
      );
      final otherServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(otherServer.close);
      other.serve(otherServer).ignore();
      final otherUrl = url.replace(port: otherServer.port);

      final client = HttpClient();
      addTearDown(client.close);
      Future<int> postTo(Uri to) async {
        final body = mention();
        final req = await client.postUrl(to);
        signed(body, timestamp: _nowTs()).forEach(req.headers.set);
        req.add(body);
        final res = await req.close();
        await res.drain<void>();
        return res.statusCode;
      }

      // The bucket refills while this runs, so post until it is empty.
      var status = 200;
      for (var i = 0; i < 1000 && status == 200; i++) {
        status = await postTo(url);
      }
      expect(status, 429);
      // A burst, not one post: a shared bucket earns a token back every
      // 100 ms, but 50 in a row would take it 5 s.
      for (var i = 0; i < 50; i++) {
        expect(await postTo(otherUrl), 200, reason: 'post $i to the other');
      }
    });

    test('a body over the cap is 413 and tells Slack not to retry, '
        'whether its length is declared or chunked', () async {
      // Declared: the relay answers from the header alone, so no body is
      // sent; writing one would race the relay closing the connection.
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        url.port,
      );
      addTearDown(socket.destroy);
      socket.write(
        'POST ${url.path} HTTP/1.1\r\nhost: 127.0.0.1\r\n'
        'content-length: ${RelayServer.defaultMaxBodyBytes + 1}\r\n\r\n',
      );
      final answer = utf8.decode(await socket.expand((b) => b).toList());
      expect(answer, startsWith('HTTP/1.1 413 '));
      expect(answer.toLowerCase(), contains('\r\nx-slack-no-retry: 1\r\n'));

      final body = Uint8List(RelayServer.defaultMaxBodyBytes + 1);
      final chunked = await postReadingNoRetry(
        body,
        signed(body, timestamp: _nowTs()),
        declareLength: false,
      );
      expect((chunked.$1, chunked.$3), (413, '1'));
    });

    test('a 401, a 400 and a 403 leave Slack free to retry', () async {
      final foreign = mention(workspace: 'T999');
      final (foreignStatus, _, foreignNoRetry) = await postReadingNoRetry(
        foreign,
        signed(foreign, timestamp: _nowTs()),
      );
      expect((foreignStatus, foreignNoRetry), (403, null));

      final body = mention();
      final forged = signed(body, timestamp: _nowTs())
        ..['X-Slack-Signature'] = 'v0=${'0' * 64}';
      final (forgedStatus, _, forgedNoRetry) = await postReadingNoRetry(
        body,
        forged,
      );
      expect((forgedStatus, forgedNoRetry), (401, null));

      final junk = utf8.encode('not a delivery');
      final (junkStatus, _, junkNoRetry) = await postReadingNoRetry(
        junk,
        signed(junk, timestamp: _nowTs()),
      );
      expect((junkStatus, junkNoRetry), (400, null));
    });

    test('a forged signature is 401 and nothing is recorded', () async {
      final body = mention();
      final h = signed(body, timestamp: _nowTs())
        ..['X-Slack-Signature'] = 'v0=${'0' * 64}';
      final (status, _) = await post(body, h);
      expect(status, 401);
      expect(logbook.requests, isEmpty);
    });
  });
}

/// The RelayServer checks against the real clock.
String _nowTs() => '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';

/// A logbook write socket that answers `ok <id>` to each request.
final class _FakeLogbook {
  _FakeLogbook._(this._server, this.socket, this._dir);

  static Future<_FakeLogbook> start() async {
    final dir = await Directory.systemTemp.createTemp('slack_relay');
    final path = '${dir.path}/w.sock';
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    final logbook = _FakeLogbook._(server, LogbookSocket.parse(path)!, dir);
    server.listen(logbook._serve);
    return logbook;
  }

  final ServerSocket _server;
  final Directory _dir;
  final LogbookSocket socket;
  final requests = <Uint8List>[];

  Future<void> _serve(Socket s) async {
    final b = BytesBuilder();
    await s.forEach(b.add);
    final request = b.takeBytes();
    requests.add(request);
    s.write('ok ${ObjectId.of(request).hex}\n');
    await s.close();
  }

  static (Kind, Uint8List) parse(Uint8List request) {
    final first = request.indexOf(0x0a);
    final second = request.indexOf(0x0a, first + 1);
    return (
      Kind.parse(utf8.decode(request.sublist(0, first)))!,
      Uint8List.sublistView(request, second + 1),
    );
  }

  Future<void> stop() async {
    await _server.close();
    await _dir.delete(recursive: true);
  }
}
