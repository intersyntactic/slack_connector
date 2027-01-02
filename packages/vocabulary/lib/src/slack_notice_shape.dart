import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnsweredCardShape,
        ApprovalCardShape,
        LiveTextShape,
        NoticeShape,
        OrdinaryPostShape,
        PostShape;

import 'slack_kept_apart.dart';
import 'slack_post_shape.dart';

/// The most UTF-16 code units of a notice's sentence, once escaped: the most
/// Slack takes in a text object.
const slackNoticeMaxLength = 3000;

/// Each of Slack's shapes for a notice that something was refused: the flight
/// director's sentence, whole, in one `context` block, which Slack shows
/// small and grey. No [SlackPostShape] has blocks, so no agent's post can
/// look like one.
///
/// It has no top-level `text`: Slack then tries to make one, which phone
/// notifications show and screen readers read, from the kinds of block it
/// supports. It doesn't say whether `context` is one. It says nothing about
/// starting again, since nobody can close a trajectory from Slack.
enum SlackNoticeShape {
  /// A reply in a thread.
  thread(inThread: true),

  /// A top-level message in a DM.
  directMessage(inThread: false);

  const SlackNoticeShape({required this.inThread});

  /// Whether this shape pins `thread_ts`.
  final bool inThread;

  /// This shape as JSON, the data Nick signs off.
  JsonObject get json => JsonObject.of({
    'platform': slackPlatform.value,
    'driver': slackPostDriver,
    'webRequests': slackChatPostMessageJson,
    'notice': {
      'body': {
        'object': {
          'channel': {'pinned': slackChannelPin.value},
          if (inThread) 'thread_ts': {'pinned': slackThreadPin.value},
          'unfurl_links': {'fixed': false},
          'unfurl_media': {'fixed': false},
          'blocks': {
            'list': [
              {
                'object': {
                  'type': {'fixed': 'context'},
                  'elements': {
                    'list': [
                      {
                        'object': {
                          'type': {'fixed': 'plain_text'},
                          'text': {
                            'sentence': {
                              'escape': slackKeptApart,
                              'maxLength': slackNoticeMaxLength,
                            },
                          },
                          'emoji': {'fixed': false},
                        },
                      },
                    ],
                  },
                },
              },
            ],
          },
        },
      },
    },
  });

  /// This shape, read from [json] as the flight director reads it.
  NoticeShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values)
      switch (PostShape.fromJson(JsonValue.parse(s.json))) {
        final NoticeShape shape => shape,
        AnsweredCardShape() ||
        ApprovalCardShape() ||
        LiveTextShape() ||
        OrdinaryPostShape() => throw StateError('$s is not a notice'),
      },
  ];
}
