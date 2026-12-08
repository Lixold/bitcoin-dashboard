/// Decodes the HTML entities a feed title may still carry.
///
/// `cron-news-*` already decodes entities once when it strips the
/// publisher's markup (#140), so a title normally arrives as plain text.
/// The contract in ADR-0005 still allows one through, and a headline that
/// reads `It&#8217;s` is a broken headline, so the app decodes on display
/// as the issue decided.
///
/// **One pass, never a loop.** A title that literally says `&amp;lt;`
/// becomes `&lt;` and stays that way; decoding until nothing changes would
/// turn text the publisher escaped on purpose into markup characters.
///
/// Numeric references (`&#8217;`, `&#x2019;`) decode to any valid code
/// point. Named ones decode from the short list below — the ones news
/// feeds actually emit. An entity outside it, or a number that is no
/// valid code point, is left exactly as written rather than guessed at.
String decodeHtmlEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(_entity, (match) {
    final body = match.group(1)!;
    if (body.startsWith('#')) {
      final isHex = body.length > 1 && (body[1] == 'x' || body[1] == 'X');
      final digits = body.substring(isHex ? 2 : 1);
      final code = int.tryParse(digits, radix: isHex ? 16 : 10);
      if (code == null || !_isScalarValue(code)) return match.group(0)!;
      return String.fromCharCode(code);
    }
    return _named[body] ?? match.group(0)!;
  });
}

final RegExp _entity = RegExp(
  '&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});',
);

/// A Unicode scalar value: in range and not a surrogate half.
bool _isScalarValue(int code) =>
    code > 0 && code <= 0x10FFFF && (code < 0xD800 || code > 0xDFFF);

const Map<String, String> _named = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'hellip': '…',
  'ndash': '–',
  'mdash': '—',
  'lsquo': '‘',
  'rsquo': '’',
  'ldquo': '“',
  'rdquo': '”',
  'laquo': '«',
  'raquo': '»',
  'bdquo': '„',
  'sbquo': '‚',
  'euro': '€',
  'auml': 'ä',
  'ouml': 'ö',
  'uuml': 'ü',
  'Auml': 'Ä',
  'Ouml': 'Ö',
  'Uuml': 'Ü',
  'szlig': 'ß',
};
