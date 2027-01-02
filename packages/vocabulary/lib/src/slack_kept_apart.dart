/// What keeps a character apart from the next, unseen. It takes no part in
/// the order words are shown in.
const _zeroWidthSpace = '\u200b';

/// An escape table for text our side writes into Slack's `plain_text`: each
/// ASCII punctuation character, and the commonest others, followed by a
/// [_zeroWidthSpace].
///
/// Slack may read `&lt;`, `<!date^...>`, `:emoji:`, `@here` or `~struck~` as
/// something other than its characters. A character that isn't part of what
/// one would start stops that.
final slackKeptApart = <String, String>{
  for (final c in [
    for (var code = 0x21; code < 0x7f; code++)
      if (!_letterOrDigit.hasMatch(String.fromCharCode(code)))
        String.fromCharCode(code),
    // Latin punctuation and symbols, and arrows; then the Arabic comma
    // and percent sign.
    ...'¡¢£¤¥¦§¨©«¬®¯°±´¶·¸»¿×÷‐‑‒–—―‘’‚“”„†‡•…‰‹›⁄€№™←↑→↓↔⇐⇒⇔−∞≈≠≤≥'.split(''),
    '\u060c',
    '\u066a',
  ])
    c: '$c$_zeroWidthSpace',
};

final _letterOrDigit = RegExp(r'[A-Za-z0-9]');
