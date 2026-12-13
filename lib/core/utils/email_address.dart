import 'package:flutter/services.dart';

/// Characters a phone keyboard, autofill or a paste can slip into an email
/// address without the user seeing them: zero-width spaces and joiners,
/// direction marks, word joiners, the byte-order mark and soft hyphens.
final _invisible = RegExp(
  '[\u00AD\u180E\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF]',
);

final _whitespace = RegExp(r'\s', unicode: true);

/// What the user typed, as Firebase needs it.
///
/// Keyboards with suggestions on add a space after "." or "@" (Gboard turns
/// `name@gmail.com` into `name@gmail. com`), capitalise the first letter, or
/// switch to full-width punctuation; trimming the ends is not enough, and
/// Firebase answers any of these with `invalid-email`. So: drop every space
/// and invisible character wherever it is, turn full-width and ideographic
/// "@" and "." into plain ones, drop a pasted `mailto:` and a trailing dot,
/// and lower-case it (Firebase matches email addresses without case).
String normalizeEmail(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.runes) {
    var r = rune;
    // Full-width ASCII (U+FF01–U+FF5E), e.g. ＠ and ．, to plain ASCII.
    if (r >= 0xFF01 && r <= 0xFF5E) r -= 0xFEE0;
    // Ideographic and small full stops.
    if (r == 0x3002 || r == 0xFF61 || r == 0xFE52) r = 0x2E;
    // Small commercial at.
    if (r == 0xFE6B) r = 0x40;
    buffer.writeCharCode(r);
  }
  var email = buffer
      .toString()
      .replaceAll(_invisible, '')
      .replaceAll(_whitespace, '')
      .toLowerCase();
  if (email.startsWith('mailto:')) email = email.substring(7);
  while (email.endsWith('.')) {
    email = email.substring(0, email.length - 1);
  }
  return email;
}

/// One domain label: letters (any script), digits and inner hyphens.
final _domainLabel = RegExp(r'^[\p{L}\p{N}](?:[\p{L}\p{N}-]*[\p{L}\p{N}])?$',
    unicode: true);

/// The top-level domain: at least two letters (com, in, co, technology…).
final _tld = RegExp(r'^\p{L}{2,}$', unicode: true);

/// Null when [raw] is a usable email address once normalized, otherwise
/// what is wrong with it, for the field's error text.
///
/// Deliberately broad: any provider (Gmail, Outlook, Yahoo, iCloud, a work
/// or school domain, country domains like .co.in), dots and `+tags` in the
/// name, subdomains and long or international domain names all pass.
/// Firebase is the final judge; this only catches what is plainly not an
/// address before the round trip.
String? emailError(String? raw) {
  final email = normalizeEmail(raw ?? '');
  if (email.isEmpty) return 'Enter your email address';
  final at = email.lastIndexOf('@');
  if (at < 0 || email.indexOf('@') != at) {
    return 'Enter a valid email, like name@gmail.com';
  }
  final local = email.substring(0, at);
  final domain = email.substring(at + 1);
  if (local.isEmpty ||
      local.length > 64 ||
      local.startsWith('.') ||
      local.endsWith('.') ||
      local.contains('..')) {
    return 'Enter a valid email, like name@gmail.com';
  }
  final labels = domain.split('.');
  if (labels.length < 2 ||
      domain.length > 253 ||
      !labels.every(_domainLabel.hasMatch) ||
      !_tld.hasMatch(labels.last)) {
    return 'Check the part after @, like gmail.com';
  }
  return null;
}

/// Keeps spaces out of an email field as they are typed, so a keyboard's
/// automatic space after "." never lands in it.
final emailInputFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.deny(_whitespace),
];
