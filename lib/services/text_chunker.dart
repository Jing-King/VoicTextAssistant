/// Splits text at sentence boundaries, avoiding false splits in code.
class TextChunker {
  /// Split [text] into sentences. Handles prose and code patterns.
  ///
  /// Avoids splitting on dots in:
  /// - Numbers like `1.5` or `.05`
  /// - Method calls like `object.method()`
  /// - File extensions like `file.dart`
  /// - Abbreviations like `e.g.` or `Dr.`
  /// - URLs like `example.com/page`
  static List<String> chunk(String text) {
    // Strategy: protect false boundaries first, split, then restore.
    final protected = <String, String>{};
    int counter = 0;

    String protect(RegExp pattern, String input) {
      return input.replaceAllMapped(pattern, (m) {
        final key = '\x00${counter++}\x00';
        protected[key] = m.group(0)!;
        return key;
      });
    }

    String restore(String input) {
      protected.forEach((key, value) {
        input = input.replaceAll(key, value);
      });
      return input;
    }

    String work = text;

    // Protect code-like dots.
    work = protect(RegExp(r'\b[a-zA-Z_]+\.[a-zA-Z_]+'), work);           // object.method
    work = protect(RegExp(r'\b\d+\.\d+'), work);                         // 1.5
    work = protect(RegExp(r'(?<=\d)\.(?=\d)'), work);                    // .5
    work = protect(RegExp(r'\b[a-z]+\.[a-z]{2,4}\b'), work);             // file.dart
    work = protect(RegExp(r'\b(?:Mr|Mrs|Ms|Dr|Prof|e\.g|i\.e|etc)\.'), work); // abbreviations
    work = protect(RegExp(r'[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}(?:[/?#]\S*)?'), work); // URLs

    // Now split at real sentence boundaries.
    // Split at . ! ? that are followed by whitespace and then a capital letter
    // or end of string.
    final parts = work.split(RegExp(r'(?<=[.!?])\s+(?=[A-Z])'));

    // For trailing text after the last sentence, split on any .!?
    final result = <String>[];
    for (int i = 0; i < parts.length; i++) {
      String part = parts[i].trim();
      if (part.isEmpty) continue;

      if (i == parts.length - 1) {
        // Last part: also split on any remaining . ! ? (lowercase follows)
        final subParts = part.split(RegExp(r'(?<=[.!?])\s+'));
        for (final sp in subParts) {
          final trimmed = sp.trim();
          if (trimmed.isNotEmpty) result.add(trimmed);
        }
      } else {
        result.add(part);
      }
    }

    // Restore protected patterns.
    return result.map(restore).where((s) => s.isNotEmpty).toList();
  }
}
