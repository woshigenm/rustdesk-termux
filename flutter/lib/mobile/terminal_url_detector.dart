import 'package:xterm/xterm.dart';

/// A URL found in terminal text or in a terminal buffer line.
///
/// [rawText] is the exact URL text as it appeared in the terminal, with
/// trailing punctuation removed (for example `www.example.com/path`).
/// [uri] is the normalized URI that can be opened; shorthand `www.` URLs are
/// normalized to `https://www...`.
///
/// [start] is inclusive and [end] is exclusive. For plain text matches these
/// are UTF-16 code unit offsets in the source string. For buffer matches these
/// are terminal cell columns on [line] (also exposed as [startColumn] and
/// [endColumn]).
class TerminalUrlMatch {
  const TerminalUrlMatch({
    required this.rawText,
    required this.uri,
    required this.displayText,
    required this.start,
    required this.end,
    this.line = 0,
  });

  /// Exact matched URL text from the terminal, without trailing punctuation.
  final String rawText;

  /// Normalized URI suitable for opening.
  final Uri uri;

  /// Normalized text for displaying in UI, usually [uri] serialized.
  final String displayText;

  /// Inclusive start offset (text offset or cell column).
  final int start;

  /// Exclusive end offset (text offset or cell column).
  final int end;

  /// Buffer line index for buffer matches; attached line number for text
  /// matches (defaults to 0).
  final int line;

  /// Inclusive start cell column (alias of [start]).
  int get startColumn => start;

  /// Exclusive end cell column (alias of [end]).
  int get endColumn => end;

  /// Whether [column] is inside the URL's cell range.
  bool containsColumn(int column) => column >= start && column < end;

  /// Buffer offsets covering this match on a single line.
  CellOffset get startOffset => CellOffset(start, line);

  /// Exclusive buffer end offset covering this match on a single line.
  CellOffset get endOffset => CellOffset(end, line);

  @override
  String toString() => 'TerminalUrlMatch(rawText: $rawText, uri: $uri, '
      'start: $start, end: $end, line: $line)';
}

/// Finds all http/https URLs (and `www.` shorthand) in [text].
///
/// Matches that start inside a longer word or scheme are ignored. Trailing
/// sentence punctuation such as `.,;:!?)]}` and common Chinese punctuation is
/// stripped, while balanced brackets inside a URL are preserved.
///
/// [line] is attached to every returned match; [start] and [end] are UTF-16
/// code unit offsets in [text].
List<TerminalUrlMatch> findTerminalUrls(String text, {int line = 0}) {
  if (text.isEmpty) return const [];

  final matches = <TerminalUrlMatch>[];
  var searchFrom = 0;

  for (final startMatch in _urlStartPattern.allMatches(text)) {
    if (startMatch.start < searchFrom) continue;

    final start = startMatch.start;
    final token = startMatch.group(0)!;
    if (!_isValidStartBoundary(text, start, token)) continue;

    final scanEnd = _scanUrlEnd(text, start);
    final match = _buildMatch(text, start, scanEnd, line);
    if (match != null) {
      matches.add(match);
      searchFrom = match.end;
    } else {
      searchFrom = scanEnd > start ? scanEnd : start + 1;
    }
  }

  return matches;
}

/// Returns the first URL found in [text], or null when there is none.
TerminalUrlMatch? findFirstTerminalUrl(String text, {int line = 0}) {
  final matches = findTerminalUrls(text, line: line);
  return matches.isEmpty ? null : matches.first;
}

/// Finds the first URL in selected terminal text.
///
/// Selection text may contain newlines, shell prompts, or multiple URLs; the
/// returned offsets are relative to [selectionText] and [TerminalUrlMatch.line]
/// is 0. Use [TerminalUrlMatch.rawText] or [TerminalUrlMatch.uri] to open it.
TerminalUrlMatch? findFirstTerminalUrlInSelection(String selectionText) {
  return findFirstTerminalUrl(selectionText);
}

/// Parses a raw URL string into a normalized [Uri].
///
/// Only `http` and `https` URLs are accepted. Strings beginning with `www.`
/// get an implicit `https://` prefix. Surrounding whitespace and trailing
/// punctuation are ignored. Returns null for other schemes or invalid URLs.
Uri? parseTerminalUrlUri(String raw) {
  final cleaned = _trimTrailingUrlPunctuation(raw.trim());
  if (cleaned.isEmpty) return null;

  final String candidate;
  if (cleaned.toLowerCase().startsWith('www.')) {
    candidate = 'https://$cleaned';
  } else if (_hasHttpSchemePrefix(cleaned)) {
    candidate = cleaned;
  } else {
    return null;
  }

  final uri = Uri.tryParse(candidate);
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (uri.host.isEmpty) return null;
  return uri;
}

/// Returns the normalized URL string, or null when [raw] is not an allowed
/// http/https (or `www.`) URL.
String? normalizeTerminalUrl(String raw) {
  return parseTerminalUrlUri(raw)?.toString();
}

/// Whether [url] may be opened by the terminal.
///
/// Accepts a [String] or [Uri] and allows only `http` and `https` URLs with a
/// non-empty host. `www.` strings are normalized to `https://` first. Schemes
/// such as `javascript:`, `file:`, `ftp:`, `mailto:`, and `data:` are rejected.
bool isAllowedOpenUrl(Object? url) {
  final Uri? uri;
  if (url is Uri) {
    uri = url;
  } else if (url is String) {
    uri = parseTerminalUrlUri(url);
  } else {
    return false;
  }
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;
  return uri.host.isNotEmpty;
}

/// Finds URLs on a single physical history buffer line.
///
/// Returned matches use cell columns for [TerminalUrlMatch.start] and
/// [TerminalUrlMatch.end] and attach [line] as the line number.
///
/// Limitation: matching is intentionally scoped to one physical buffer line.
/// A URL split across terminal auto-wrap rows is not detected yet.
List<TerminalUrlMatch> findTerminalUrlsInBufferLine(Buffer buffer, int line) {
  if (line < 0 || line >= buffer.height) return const [];

  final projection = _LineProjection.fromBufferLine(buffer.lines[line]);
  if (projection.text.isEmpty) return const [];

  final textMatches = findTerminalUrls(projection.text, line: line);
  if (textMatches.isEmpty) return const [];

  return [
    for (final match in textMatches)
      TerminalUrlMatch(
        rawText: match.rawText,
        uri: match.uri,
        displayText: match.displayText,
        start: projection.startColumnForOffset(match.start),
        end: projection.endColumnForOffset(match.end),
        line: line,
      ),
  ];
}

/// Finds the URL at [column] on [line] of [buffer].
///
/// A column hits a URL when it lies in the inclusive start .. exclusive end
/// cell range. Columns on the trailing separator/punctuation just after the
/// URL do not match. Columns before the URL or on an empty line return null.
///
/// Limitation: only the given physical buffer line is examined; URLs wrapped
/// across multiple terminal rows are not detected yet.
TerminalUrlMatch? findTerminalUrlInBufferLineAtColumn(
  Buffer buffer,
  int line,
  int column,
) {
  if (column < 0) return null;
  for (final match in findTerminalUrlsInBufferLine(buffer, line)) {
    if (match.containsColumn(column)) return match;
  }
  return null;
}

/// Finds the URL at [position] in [buffer].
///
/// See [findTerminalUrlInBufferLineAtColumn] for column boundary semantics and
/// the single-line (no auto-wrap) limitation.
TerminalUrlMatch? findTerminalUrlAtCell(Buffer buffer, CellOffset position) {
  return findTerminalUrlInBufferLineAtColumn(buffer, position.y, position.x);
}

/// Finds the URL at [position] in [terminal]'s active buffer.
TerminalUrlMatch? findTerminalUrlAtTerminalCell(
  Terminal terminal,
  CellOffset position,
) {
  return findTerminalUrlAtCell(terminal.buffer, position);
}

final _urlStartPattern = RegExp(r'https?://|www\.', caseSensitive: false);

const _trailingPunctuation = <int>{
  0x2E, // .
  0x2C, // ,
  0x3B, // ;
  0x3A, // :
  0x21, // !
  0x3F, // ?
  0x22, // "
  0x27, // '
  0x3002, // 。
  0xFF0C, // ，
  0x3001, // 、
  0xFF1B, // ；
  0xFF1A, // ：
  0xFF01, // ！
  0xFF1F, // ？
  0x300D, // 」
  0x300F, // 』
  0x300B, // 》
  0x3009, // 〉
  0x3011, // 】
  0xFF09, // ）
  0x201D, // ”
  0x2019, // ’
};

bool _hasHttpSchemePrefix(String value) {
  final lower = value.toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}

bool _isAsciiAlphaNum(int unit) {
  return (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A);
}

bool _isValidStartBoundary(String text, int start, String token) {
  if (start == 0) return true;
  final prev = text.codeUnitAt(start - 1);
  final isWww = token.toLowerCase() == 'www.';
  if (_isAsciiAlphaNum(prev) || prev == 0x5F) return false; // _ or alnum
  if (isWww) {
    return prev != 0x2E && prev != 0x2D && prev != 0x40; // . - @
  }
  return prev != 0x2B && prev != 0x2D && prev != 0x2E; // + - .
}

bool _isUrlTerminator(int unit) {
  if (unit <= 0x20 || unit == 0x7F) return true;
  // Quotes, angle brackets, backslash, and backtick are not part of the
  // plain-text URLs we extract.
  if (unit == 0x22 ||
      unit == 0x27 ||
      unit == 0x3C ||
      unit == 0x3E ||
      unit == 0x5C ||
      unit == 0x60) {
    return true;
  }
  // Unicode spaces.
  if (unit == 0x00A0 ||
      unit == 0x1680 ||
      (unit >= 0x2000 && unit <= 0x200A) ||
      unit == 0x2028 ||
      unit == 0x2029 ||
      unit == 0x202F ||
      unit == 0x205F ||
      unit == 0x3000 ||
      unit == 0xFEFF) {
    return true;
  }
  // General punctuation: dashes, smart quotes, ellipsis, guillemets.
  if ((unit >= 0x2010 && unit <= 0x2015) ||
      (unit >= 0x2018 && unit <= 0x201F) ||
      unit == 0x2026 ||
      (unit >= 0x2032 && unit <= 0x2033) ||
      (unit >= 0x2039 && unit <= 0x203A)) {
    return true;
  }
  // CJK punctuation.
  if ((unit >= 0x3001 && unit <= 0x3003) ||
      (unit >= 0x3008 && unit <= 0x3011) ||
      (unit >= 0x3014 && unit <= 0x301F) ||
      unit == 0x3030 ||
      unit == 0x303D ||
      unit == 0x30FB) {
    return true;
  }
  // Fullwidth punctuation forms.
  if ((unit >= 0xFF01 && unit <= 0xFF0F) ||
      (unit >= 0xFF1A && unit <= 0xFF20) ||
      (unit >= 0xFF3B && unit <= 0xFF40) ||
      (unit >= 0xFF5B && unit <= 0xFF65)) {
    return true;
  }
  return false;
}

bool _looksLikeUrlStartAt(String text, int index) {
  if (index >= text.length) return false;
  final match = _urlStartPattern.matchAsPrefix(text, index);
  if (match == null) return false;
  return _isValidStartBoundary(text, index, match.group(0)!);
}

int _scanUrlEnd(String text, int start) {
  var index = start;
  var parens = 0;
  var squares = 0;
  var braces = 0;

  while (index < text.length) {
    final unit = text.codeUnitAt(index);
    if (_isUrlTerminator(unit)) break;

    // A comma or semicolon immediately followed by another URL separates
    // URLs instead of being part of the first one.
    if ((unit == 0x2C || unit == 0x3B) &&
        _looksLikeUrlStartAt(text, index + 1)) {
      break;
    }

    if (unit == 0x28) {
      parens++;
    } else if (unit == 0x29) {
      if (parens == 0) break;
      parens--;
    } else if (unit == 0x5B) {
      squares++;
    } else if (unit == 0x5D) {
      if (squares == 0) break;
      squares--;
    } else if (unit == 0x7B) {
      braces++;
    } else if (unit == 0x7D) {
      if (braces == 0) break;
      braces--;
    }

    index++;
  }

  return index;
}

TerminalUrlMatch? _buildMatch(String text, int start, int scanEnd, int line) {
  if (scanEnd <= start) return null;
  final cleaned = _trimTrailingUrlPunctuation(text.substring(start, scanEnd));
  if (cleaned.isEmpty) return null;

  final uri = parseTerminalUrlUri(cleaned);
  if (uri == null) return null;

  return TerminalUrlMatch(
    rawText: cleaned,
    uri: uri,
    displayText: uri.toString(),
    start: start,
    end: start + cleaned.length,
    line: line,
  );
}

String _trimTrailingUrlPunctuation(String value) {
  var end = value.length;

  int countUnit(int unit, int limit) {
    var count = 0;
    for (var i = 0; i < limit; i++) {
      if (value.codeUnitAt(i) == unit) count++;
    }
    return count;
  }

  while (end > 0) {
    final unit = value.codeUnitAt(end - 1);
    if (_trailingPunctuation.contains(unit)) {
      end--;
      continue;
    }

    // Drop unmatched closing brackets only; balanced ones belong to the URL.
    if (unit == 0x29 || unit == 0x5D || unit == 0x7D) {
      final open = unit == 0x29
          ? 0x28
          : unit == 0x5D
              ? 0x5B
              : 0x7B;
      if (countUnit(unit, end) > countUnit(open, end)) {
        end--;
        continue;
      }
    }

    // Likewise drop an unbalanced opening bracket left at the very end.
    if (unit == 0x28 || unit == 0x5B || unit == 0x7B) {
      final close = unit == 0x28
          ? 0x29
          : unit == 0x5B
              ? 0x5D
              : 0x7D;
      if (countUnit(unit, end) > countUnit(close, end)) {
        end--;
        continue;
      }
    }

    break;
  }

  return value.substring(0, end);
}

class _ProjectedChar {
  const _ProjectedChar({
    required this.textStart,
    required this.textEnd,
    required this.column,
    required this.cellWidth,
  });

  final int textStart;
  final int textEnd;
  final int column;
  final int cellWidth;
}

/// Text of a buffer line plus a mapping from text offsets to cell columns.
///
/// xterm stores cells in columns, while wide characters occupy two columns and
/// skipped continuation cells have width zero. This projection preserves the
/// column offset of empty leading cells and handles wide characters.
class _LineProjection {
  _LineProjection(this.text, this._chars);

  factory _LineProjection.fromBufferLine(BufferLine line) {
    final builder = StringBuffer();
    final chars = <_ProjectedChar>[];
    var textOffset = 0;

    final cellCount = line.length;
    for (var column = 0; column < cellCount; column++) {
      final codePoint = line.getCodePoint(column);
      final width = line.getWidth(column);
      if (codePoint == 0 || width <= 0) continue;

      final char = String.fromCharCode(codePoint);
      builder.write(char);
      chars.add(
        _ProjectedChar(
          textStart: textOffset,
          textEnd: textOffset + char.length,
          column: column,
          cellWidth: width,
        ),
      );
      textOffset += char.length;
    }

    return _LineProjection(builder.toString(), chars);
  }

  final String text;
  final List<_ProjectedChar> _chars;

  int startColumnForOffset(int offset) {
    for (final char in _chars) {
      if (offset >= char.textStart && offset < char.textEnd) {
        return char.column;
      }
    }
    // Fallback for empty matches or an offset at end of line.
    return _chars.isEmpty ? 0 : _chars.last.column + _chars.last.cellWidth;
  }

  int endColumnForOffset(int offset) {
    for (final char in _chars) {
      if (offset > char.textStart && offset <= char.textEnd) {
        return char.column + char.cellWidth;
      }
    }
    if (_chars.isEmpty) return 0;
    return offset <= 0
        ? _chars.first.column
        : _chars.last.column + _chars.last.cellWidth;
  }
}
