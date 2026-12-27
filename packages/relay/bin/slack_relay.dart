/// Runs the Slack relay: checks each delivery, records it in the logbook,
/// and only then answers Slack.
///
/// Run behind a TLS proxy, which must time out header reads (dart:io doesn't)
/// and must log neither headers nor bodies.
///
///   SLACK_SIGNING_SECRET=...  the app's signing secret
///   SLACK_TEAM_ID=T1          the one workspace taken from
///   LOGBOOK_SOCKET=/path      the logbook writer's socket, an absolute path;
///                             its sender table must let this user send
///                             `slack-event`
///   RAW_DELIVERIES_ROOT=/path the folder the bytes of each delivery are kept
///                             in for a while, an absolute path; it must
///                             exist, be this user's and open to no one else
///                             (0700), outside the logbook and its backups,
///                             and hold nothing else: the relay deletes
///                             anything in it that isn't one of its day
///                             folders
///   PORT=8086                 optional; 8086 when unset
///   HOST=127.0.0.1            optional; loopback, for a proxy on this machine
///
/// Slack: Event Subscriptions, Slash Commands and Interactivity all at
/// `https://<host>/webhook/slack`.
library;

import 'dart:io';

import 'package:is_relay/is_relay.dart';
import 'package:is_slack_relay/is_slack_relay.dart';
import 'package:is_slack_vocabulary/is_slack_vocabulary.dart';

Future<void> main() async {
  final env = Platform.environment;
  void abort(String why) {
    stderr.writeln('abort: $why');
    exit(78);
  }

  final secret = SlackSigningSecret.parse(env['SLACK_SIGNING_SECRET'] ?? '');
  if (secret == null) return abort('SLACK_SIGNING_SECRET is not set');
  final rawWorkspace = env['SLACK_TEAM_ID'] ?? '';
  // A comma or space means a list: one relay takes one workspace.
  final workspace = rawWorkspace.contains(RegExp(r'[,\s]'))
      ? null
      : SlackWorkspaceId.parse(rawWorkspace);
  if (workspace == null) {
    return abort('SLACK_TEAM_ID is not one workspace id');
  }
  final logbook = LogbookSocket.parse(env['LOGBOOK_SOCKET'] ?? '');
  if (logbook == null) return abort('LOGBOOK_SOCKET is not an absolute path');
  final rawRoot = env['RAW_DELIVERIES_ROOT'] ?? '';
  if (!rawRoot.startsWith('/')) {
    return abort('RAW_DELIVERIES_ROOT is not an absolute path');
  }
  final rawDeliveries = RawDeliveriesInDayFolders.open(Directory(rawRoot));
  if (rawDeliveries == null) {
    return abort(
      'RAW_DELIVERIES_ROOT is not an existing folder open only to this user',
    );
  }
  final rawPort = env['PORT'] ?? '';
  final port = rawPort.isEmpty ? 8086 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    return abort('PORT "$rawPort" is not a port number');
  }
  final rawHost = env['HOST'] ?? '';
  final address = InternetAddress.tryParse(
    rawHost.isEmpty ? '127.0.0.1' : rawHost,
  );
  if (address == null) return abort('HOST "$rawHost" is not an IP address');

  final relay = slackRelayServer(
    check: SlackDeliveryCheck(secret: secret, workspace: workspace),
    logbook: logbook,
    rawDeliveries: rawDeliveries,
  );
  final server = await HttpServer.bind(address, port);
  stdout.writeln('slack relay on ${address.address}:${server.port}');
  if (!address.isLoopback) {
    // Plain HTTP: signed Slack bodies cross the wire in clear unless a TLS
    // proxy is the only thing that can reach this port.
    stderr.writeln(
      'warning: serving plain HTTP on ${address.address}, not loopback',
    );
  }
  await relay.serve(server);
}
