/// Strips markdown, code syntax, and formatting noise from text
/// before passing it to the TTS engine, so it reads naturally.
class TextSanitizer {
  /// Detect whether [text] is predominantly code (symbols, punctuation, camelCase).
  static bool isMostlyCode(String text) {
    if (text.length < 20) return false;

    int codeSignals = 0;
    codeSignals += RegExp(r'[{}();=<>\[\]]').allMatches(text).length;
    codeSignals += RegExp(r'\b(function|class|def|const|let|var|import|return|if|for|while)\b')
        .allMatches(text)
        .length;
    codeSignals += RegExp(r'\b[a-z]+[A-Z][a-z]*\b').allMatches(text).length; // camelCase
    codeSignals += RegExp(r'[{}();]').allMatches(text).length;
    codeSignals += '`'.allMatches(text).length;

    return codeSignals > text.length / 30;
  }

  /// Clean text for natural TTS reading. Aggressive stripping for code,
  /// lighter touch for prose.
  static String sanitize(String input, {bool aggressive = false}) {
    String output = input;

    // 0. Unicode normalization: strip combining diacritics (U+0300–U+036F),
    //    zero-width characters, and other invisible codepoints that TTS can't pronounce.
    output = output.replaceAll(RegExp(r'[\u0300-\u036F\u1AB0-\u1AFF\u20D0-\u20FF\uFE00-\uFE0F\u200B-\u200F\u2028-\u202F\u00AD\u2060\uFEFF]'), '');
    // 1. URLs: keep just the domain name.
    output = output.replaceAllMapped(
      RegExp(r'(https?://)([a-zA-Z0-9.-]+\.[a-zA-Z]{2,})(/[^\s]*)?'),
      (m) => m.group(2) ?? '',
    );

    // 2. Markdown bold / italics / inline code: strip markers.
    output = output.replaceAll(RegExp(r'(\*\*|__|\*|_|`|~~)'), '');

    // 3. Headers: '# Heading' → 'Heading'.
    output = output.replaceAll(RegExp(r'^#+\s+', multiLine: true), '');

    // 4. List markers: '- item' or '1. item' → 'item'.
    output = output.replaceAll(
      RegExp(r'^\s*[-*+]\s+', multiLine: true),
      '',
    );
    output = output.replaceAll(
      RegExp(r'^\s*\d+\.\s+', multiLine: true),
      '',
    );

    // 5. Strip horizontal rules and blockquote markers.
    output = output.replaceAll(RegExp(r'^[-*_]{3,}\s*$', multiLine: true), '');
    output = output.replaceAll(RegExp(r'^>\s+', multiLine: true), '');

    // 6. CamelCase / PascalCase splitting: insert spaces.
    output = output.replaceAllMapped(
      RegExp(r'\b([a-z]+)([A-Z][a-z]+)\b'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );
    output = output.replaceAllMapped(
      RegExp(r'\b([A-Z][a-z]+)([A-Z][a-z]+)\b'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );

    // 7. snake_case → spaces.
    output = output.replaceAll('_', ' ');

    if (aggressive) {
      // 8. Code punctuation → pause.
      output = output.replaceAll(RegExp(r'[{}();=<>\[\].]'), '. ');
    }

    // 9. Newlines → single space. Newlines otherwise read as long pauses in
    //    the TTS engine; line-wrapped pasted text should flow smoothly.
    output = output.replaceAll(RegExp(r'[\r\n]+'), ' ');

    // 10. Remove leftover backtick-fenced code block markers.
    output = output.replaceAll(RegExp(r'```[a-z]*\n', multiLine: true), '');
    output = output.replaceAll('```', '');

    // 11. Collapse whitespace.
    output = output.replaceAll(RegExp(r'[ \t]+'), ' ');
    output = output.trim();

    return output;
  }

  /// Smart sanitize: auto-detects code vs prose and applies appropriate level.
  static String smart(String text) {
    return sanitize(text, aggressive: isMostlyCode(text));
  }
}
