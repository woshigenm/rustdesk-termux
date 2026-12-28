import 'package:flutter_hbb/mobile/terminal_url_detector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  group('findTerminalUrls', () {
    test('finds common http and https URLs', () {
      const text = 'visit http://example.com and https://example.org/page';
      final matches = findTerminalUrls(text);

      expect(matches, hasLength(2));

      expect(matches[0].rawText, 'http://example.com');
      expect(matches[0].uri.scheme, 'http');
      expect(matches[0].uri.host, 'example.com');
      expect(matches[0].start, text.indexOf('http://example.com'));
      expect(
        matches[0].end,
        text.indexOf('http://example.com') + 'http://example.com'.length,
      );
      expect(matches[0].startColumn, matches[0].start);
      expect(matches[0].endColumn, matches[0].end);

      expect(matches[1].rawText, 'https://example.org/page');
      expect(matches[1].uri.scheme, 'https');
      expect(matches[1].uri.host, 'example.org');
      expect(matches[1].start, text.indexOf('https://example.org/page'));
      expect(
        matches[1].end,
        text.indexOf('https://example.org/page') +
            'https://example.org/page'.length,
      );
    });

    test('keeps port, path, query, and fragment', () {
      const url = 'https://example.com:8443/a/b/c?x=1&y=two#section-3';
      final match = findFirstTerminalUrl('open $url now');

      expect(match, isNotNull);
      expect(match!.rawText, url);
      expect(match.uri.scheme, 'https');
      expect(match.uri.host, 'example.com');
      expect(match.uri.port, 8443);
      expect(match.uri.path, '/a/b/c');
      expect(match.uri.query, 'x=1&y=two');
      expect(match.uri.fragment, 'section-3');
      expect(match.displayText, url);
    });

    test('keeps unicode path characters and trims Chinese punctuation', () {
      const text = '打开 https://example.com/路径?q=测试#片段。然后继续';
      final match = findFirstTerminalUrl(text);

      expect(match, isNotNull);
      expect(match!.rawText, 'https://example.com/路径?q=测试#片段');
      expect(match.uri.scheme, 'https');
      expect(match.uri.host, 'example.com');
      expect(match.start, text.indexOf('https://'));
      expect(
        match.end,
        match.start + 'https://example.com/路径?q=测试#片段'.length,
      );
    });

    test('strips trailing English punctuation', () {
      for (final suffix in ['.', ',', ';', ':', '!', '?', ')', ']', '}']) {
        final text = 'see https://example.com/path$suffix next';
        final matches = findTerminalUrls(text);
        expect(matches, hasLength(1), reason: 'suffix $suffix');
        expect(
          matches.single.rawText,
          'https://example.com/path',
          reason: 'suffix $suffix',
        );
        expect(
          matches.single.end,
          text.indexOf('https://example.com/path') +
              'https://example.com/path'.length,
          reason: 'suffix $suffix',
        );
      }
    });

    test('strips multiple trailing punctuation marks', () {
      const text = 'link: https://example.com/path).,;!?。 end';
      final match = findFirstTerminalUrl(text);

      expect(match, isNotNull);
      expect(match!.rawText, 'https://example.com/path');
      expect(match.uri.toString(), 'https://example.com/path');
    });

    test('strips trailing Chinese and fullwidth punctuation', () {
      for (final suffix in [
        '。',
        '，',
        '、',
        '；',
        '：',
        '！',
        '？',
        '）',
        '】',
        '》',
        '」',
        '』',
        '…',
        '”',
        '’',
      ]) {
        final text = '打开 https://example.com/path$suffix 然后继续';
        final matches = findTerminalUrls(text);
        expect(matches, hasLength(1), reason: 'suffix $suffix');
        expect(
          matches.single.rawText,
          'https://example.com/path',
          reason: 'suffix $suffix',
        );
      }
    });

    test('handles URLs wrapped in brackets and balanced internal brackets', () {
      const wrapped = '(see https://example.com/a(b)c) and done';
      final wrappedMatch = findFirstTerminalUrl(wrapped);
      expect(wrappedMatch, isNotNull);
      expect(wrappedMatch!.rawText, 'https://example.com/a(b)c');
      expect(wrappedMatch.uri.path, '/a(b)c');

      const wiki = 'https://en.wikipedia.org/wiki/Foo_(bar)';
      expect(findFirstTerminalUrl(wiki)!.rawText, wiki);

      const fullwidthWrapped = '（https://example.com/foo_(bar)）';
      expect(
        findFirstTerminalUrl(fullwidthWrapped)!.rawText,
        'https://example.com/foo_(bar)',
      );

      const squareWrapped = '[https://example.com/a]';
      expect(
        findFirstTerminalUrl(squareWrapped)!.rawText,
        'https://example.com/a',
      );

      const braceWrapped = '{https://example.com/a}';
      expect(
        findFirstTerminalUrl(braceWrapped)!.rawText,
        'https://example.com/a',
      );

      const trailingOpen = 'https://example.com/foo(';
      expect(
        findFirstTerminalUrl(trailingOpen)!.rawText,
        'https://example.com/foo',
      );
    });

    test('keeps IPv6 host brackets and port', () {
      const url = 'http://[::1]:8080/status';
      final match = findFirstTerminalUrl('curl $url');

      expect(match, isNotNull);
      expect(match!.rawText, url);
      expect(match.uri.host, '::1');
      expect(match.uri.port, 8080);
    });

    test('finds multiple URLs separated by whitespace or punctuation', () {
      const text = '一 https://one.example/a，二 http://two.example:8080/b；'
          '三 www.three.example/c';
      final matches = findTerminalUrls(text);

      expect(matches, hasLength(3));
      expect(
        matches.map((m) => m.rawText).toList(),
        [
          'https://one.example/a',
          'http://two.example:8080/b',
          'www.three.example/c',
        ],
      );
      expect(matches[0].uri.scheme, 'https');
      expect(matches[1].uri.scheme, 'http');
      expect(matches[2].uri.scheme, 'https');
      expect(matches[2].uri.host, 'www.three.example');

      for (final match in matches) {
        expect(text.substring(match.start, match.end), match.rawText);
      }
    });

    test('splits comma and semicolon separated URLs without whitespace', () {
      const text = 'https://one.example,https://two.example;www.three.example';
      final matches = findTerminalUrls(text);

      expect(
        matches.map((m) => m.rawText).toList(),
        [
          'https://one.example',
          'https://two.example',
          'www.three.example',
        ],
      );
    });

    test('normalizes www. shorthand to https', () {
      const text = 'go to www.example.com/path?x=1#top now';
      final match = findFirstTerminalUrl(text);

      expect(match, isNotNull);
      expect(match!.rawText, 'www.example.com/path?x=1#top');
      expect(match.uri.scheme, 'https');
      expect(match.uri.host, 'www.example.com');
      expect(match.uri.path, '/path');
      expect(match.uri.query, 'x=1');
      expect(match.uri.fragment, 'top');
      expect(match.displayText, 'https://www.example.com/path?x=1#top');
    });

    test('www. shorthand is case-insensitive and allows CJK prefix', () {
      const text = '访问WWW.Example.COM。结束';
      final match = findFirstTerminalUrl(text);

      expect(match, isNotNull);
      expect(match!.rawText, 'WWW.Example.COM');
      expect(match.uri.scheme, 'https');
      expect(match.uri.host.toLowerCase(), 'www.example.com');
    });

    test('does not match www. inside email or domain text', () {
      expect(findTerminalUrls('user@www.example.com'), isEmpty);
      expect(findTerminalUrls('foo.www.example.com'), isEmpty);
    });

    test('ignores non-http schemes and finds only allowed URLs', () {
      const text =
          'ftp://files.example.com file:///tmp/a mailto:user@example.com '
          'javascript:alert(1) data:text/plain,hello tel:+123 ssh://host';
      expect(findTerminalUrls(text), isEmpty);

      const mixed = 'javascript:alert(1) then https://safe.example/x';
      final matches = findTerminalUrls(mixed);
      expect(
          matches.map((m) => m.rawText).toList(), ['https://safe.example/x']);
      expect(matches.single.start, mixed.indexOf('https://'));
    });

    test('returns nothing for whitespace, punctuation, or incomplete URLs', () {
      expect(findTerminalUrls(''), isEmpty);
      expect(findTerminalUrls('   \t\n  '), isEmpty);
      expect(findTerminalUrls('。，！？'), isEmpty);
      expect(findTerminalUrls('http://'), isEmpty);
      expect(findTerminalUrls('https://'), isEmpty);
      expect(findTerminalUrls('https:///path'), isEmpty);
      expect(findTerminalUrls('www.'), isEmpty);
      expect(findFirstTerminalUrl('no links here'), isNull);
    });

    test('does not detect http inside a longer word or scheme', () {
      expect(findTerminalUrls('xhttps://example.com'), isEmpty);
      expect(findTerminalUrls('foohttps://example.com'), isEmpty);
      expect(findTerminalUrls('a.https://example.com'), isEmpty);
    });

    test('attaches the supplied line number and containsColumn semantics', () {
      const text = 'example https://a.example/x tail';
      final match = findFirstTerminalUrl(text, line: 4)!;

      expect(match.line, 4);
      expect(match.startOffset, CellOffset(match.start, 4));
      expect(match.endOffset, CellOffset(match.end, 4));
      expect(match.containsColumn(match.start), isTrue);
      expect(match.containsColumn(match.end - 1), isTrue);
      expect(match.containsColumn(match.end), isFalse);
      expect(match.containsColumn(match.start - 1), isFalse);
    });
  });

  group('URL parsing and open policy', () {
    test('parseTerminalUrlUri normalizes valid URLs', () {
      final uri = parseTerminalUrlUri(
        '  https://example.com:8443/path?q=1#frag。 ',
      );
      expect(uri, isNotNull);
      expect(uri!.scheme, 'https');
      expect(uri.host, 'example.com');
      expect(uri.port, 8443);
      expect(uri.path, '/path');
      expect(uri.query, 'q=1');
      expect(uri.fragment, 'frag');

      final www = parseTerminalUrlUri('www.example.com/a');
      expect(www, isNotNull);
      expect(www!.scheme, 'https');
      expect(www.toString(), 'https://www.example.com/a');

      expect(parseTerminalUrlUri('(https://example.com/a).'), isNull);
      expect(parseTerminalUrlUri('https://example.com/a).'), isNotNull);
      expect(parseTerminalUrlUri('https://example.com/a)').toString(),
          'https://example.com/a');
    });

    test('normalizeTerminalUrl returns normalized string or null', () {
      expect(
        normalizeTerminalUrl('www.example.com/path。'),
        'https://www.example.com/path',
      );
      expect(
        normalizeTerminalUrl('HTTP://Example.com/a'),
        isNotNull,
      );
      expect(normalizeTerminalUrl('ftp://example.com'), isNull);
      expect(normalizeTerminalUrl('example.com'), isNull);
    });

    test('parseTerminalUrlUri rejects non-http and malformed URLs', () {
      expect(parseTerminalUrlUri('ftp://example.com'), isNull);
      expect(parseTerminalUrlUri('file:///tmp/x'), isNull);
      expect(parseTerminalUrlUri('mailto:a@b.com'), isNull);
      expect(parseTerminalUrlUri('javascript:alert(1)'), isNull);
      expect(parseTerminalUrlUri('data:text/plain,hi'), isNull);
      expect(parseTerminalUrlUri('tel:+123'), isNull);
      expect(parseTerminalUrlUri('//example.com'), isNull);
      expect(parseTerminalUrlUri('http://'), isNull);
      expect(parseTerminalUrlUri('https://'), isNull);
      expect(parseTerminalUrlUri(''), isNull);
      expect(parseTerminalUrlUri('   '), isNull);
    });

    test('isAllowedOpenUrl allows only http/https with host', () {
      expect(isAllowedOpenUrl('http://example.com'), isTrue);
      expect(isAllowedOpenUrl('https://example.com:8443/a?b=1#c'), isTrue);
      expect(isAllowedOpenUrl('HTTP://LOCALHOST:3000'), isTrue);
      expect(isAllowedOpenUrl('www.example.com'), isTrue);
      expect(isAllowedOpenUrl(Uri.parse('https://example.com/x')), isTrue);

      expect(isAllowedOpenUrl('ftp://example.com'), isFalse);
      expect(isAllowedOpenUrl('file:///tmp/a'), isFalse);
      expect(isAllowedOpenUrl('mailto:user@example.com'), isFalse);
      expect(isAllowedOpenUrl('javascript:alert(1)'), isFalse);
      expect(isAllowedOpenUrl('data:text/plain,hi'), isFalse);
      expect(isAllowedOpenUrl('tel:+123'), isFalse);
      expect(isAllowedOpenUrl('https://'), isFalse);
      expect(isAllowedOpenUrl('http:///path'), isFalse);
      expect(isAllowedOpenUrl('//example.com'), isFalse);
      expect(isAllowedOpenUrl(Uri.parse('ftp://example.com')), isFalse);
      expect(isAllowedOpenUrl(Uri.parse('/relative/path')), isFalse);
      expect(isAllowedOpenUrl(null), isFalse);
      expect(isAllowedOpenUrl(42), isFalse);
    });
  });

  group('selection text helper', () {
    test('finds the first URL in selection text with offsets', () {
      const selection =
          '第一行\n访问（https://one.example/a）。然后 https://two.example/b';
      final match = findFirstTerminalUrlInSelection(selection);

      expect(match, isNotNull);
      expect(match!.rawText, 'https://one.example/a');
      expect(match.uri.toString(), 'https://one.example/a');
      expect(match.start, selection.indexOf('https://one.example/a'));
      expect(
        match.end,
        selection.indexOf('https://one.example/a') +
            'https://one.example/a'.length,
      );
      expect(match.line, 0);
      expect(selection.substring(match.start, match.end), match.rawText);
    });

    test('returns null when selection has no URL or is blank', () {
      expect(findFirstTerminalUrlInSelection(''), isNull);
      expect(findFirstTerminalUrlInSelection('   \n\t '), isNull);
      expect(findFirstTerminalUrlInSelection('just some output.'), isNull);
      expect(findFirstTerminalUrlInSelection('ftp://example.com'), isNull);
    });
  });

  group('buffer URL lookup', () {
    test('finds URLs on a buffer line and maps cell columns', () {
      final terminal = Terminal();
      const lineText =
          'see https://a.test/one and www.b.test/two then https://c.test/three.';
      terminal.write(lineText);

      final urls = findTerminalUrlsInBufferLine(terminal.buffer, 0);
      expect(urls, hasLength(3));
      expect(
        urls.map((m) => m.rawText).toList(),
        [
          'https://a.test/one',
          'www.b.test/two',
          'https://c.test/three',
        ],
      );
      expect(urls[1].uri.toString(), 'https://www.b.test/two');

      for (final url in urls) {
        expect(url.line, 0);
        final expectedStart = lineText.indexOf(url.rawText);
        expect(url.start, expectedStart, reason: url.rawText);
        expect(url.end, expectedStart + url.rawText.length,
            reason: url.rawText);
        expect(lineText.substring(url.start, url.end), url.rawText);
      }
    });

    test('hit-tests columns inside a URL and at boundaries', () {
      final terminal = Terminal();
      const lineText = 'go https://a.test/one now';
      terminal.write(lineText);
      final buffer = terminal.buffer;
      final start = lineText.indexOf('https://a.test/one');
      final urlLength = 'https://a.test/one'.length;
      final end = start + urlLength;

      final atStart = findTerminalUrlAtCell(buffer, CellOffset(start, 0));
      expect(atStart, isNotNull);
      expect(atStart!.rawText, 'https://a.test/one');
      expect(atStart.start, start);
      expect(atStart.end, end);

      final inside = findTerminalUrlAtCell(buffer, CellOffset(start + 4, 0));
      expect(inside?.rawText, 'https://a.test/one');

      final atLastCell = findTerminalUrlAtCell(buffer, CellOffset(end - 1, 0));
      expect(atLastCell?.rawText, 'https://a.test/one');

      // Exclusive end: the space right after the URL is not part of it.
      expect(findTerminalUrlAtCell(buffer, CellOffset(end, 0)), isNull);
      // Just before the URL is plain text.
      expect(findTerminalUrlAtCell(buffer, CellOffset(start - 1, 0)), isNull);
      expect(findTerminalUrlAtCell(buffer, CellOffset(-1, 0)), isNull);
      expect(findTerminalUrlAtCell(buffer, CellOffset(0, 0)), isNull);
    });

    test('hit-tests multiple URLs on the same line', () {
      final terminal = Terminal();
      const lineText =
          'one https://a.test/1 two https://b.test/2 three https://c.test/3';
      terminal.write(lineText);
      final buffer = terminal.buffer;

      final firstStart = lineText.indexOf('https://a.test/1');
      final secondStart = lineText.indexOf('https://b.test/2');
      final thirdStart = lineText.indexOf('https://c.test/3');

      expect(
        findTerminalUrlAtCell(buffer, CellOffset(firstStart, 0))?.rawText,
        'https://a.test/1',
      );
      expect(
        findTerminalUrlAtCell(buffer, CellOffset(secondStart + 3, 0))?.rawText,
        'https://b.test/2',
      );
      expect(
        findTerminalUrlAtCell(buffer, CellOffset(thirdStart, 0))?.rawText,
        'https://c.test/3',
      );

      // The separator between the first and second URL is not part of either.
      final firstEnd = firstStart + 'https://a.test/1'.length;
      expect(findTerminalUrlAtCell(buffer, CellOffset(firstEnd, 0)), isNull);
    });

    test('maps cells correctly when wide CJK characters precede the URL', () {
      final terminal = Terminal();
      const lineText = '中文 https://example.com 结束';
      terminal.write(lineText);
      final buffer = terminal.buffer;

      final url = findTerminalUrlAtTerminalCell(
        terminal,
        const CellOffset(5, 0),
      );
      expect(url, isNotNull);
      expect(url!.rawText, 'https://example.com');
      // 中(2 cols) 文(2 cols) space(1 col) => URL starts at col 5.
      expect(url.start, 5);
      // 19 ASCII URL columns => end at col 24.
      expect(url.end, 24);
      expect(findTerminalUrlAtCell(buffer, const CellOffset(23, 0)), isNotNull);
      expect(findTerminalUrlAtCell(buffer, const CellOffset(24, 0)), isNull);
      expect(findTerminalUrlAtCell(buffer, const CellOffset(4, 0)), isNull);
    });

    test('maps columns across wide characters inside a URL path', () {
      final terminal = Terminal();
      const lineText = 'open https://example.com/路径 end';
      terminal.write(lineText);
      final urls = findTerminalUrlsInBufferLine(terminal.buffer, 0);

      expect(urls, hasLength(1));
      expect(urls.single.rawText, 'https://example.com/路径');
      expect(urls.single.start, 5);
      // 20 ASCII chars ("https://example.com/"), then 2 wide CJK chars (4 cols).
      expect(urls.single.end, 5 + 20 + 4);
      expect(
        findTerminalUrlAtCell(
          terminal.buffer,
          CellOffset(urls.single.end - 1, 0),
        ),
        isNotNull,
      );
      expect(
        findTerminalUrlAtCell(terminal.buffer, CellOffset(urls.single.end, 0)),
        isNull,
      );
    });

    test('works on non-first buffer lines and handles invalid coordinates', () {
      final terminal = Terminal();
      terminal.write('first line\r\nsecond visit www.example.com/path done');
      final buffer = terminal.buffer;

      expect(findTerminalUrlsInBufferLine(buffer, 0), isEmpty);

      final urls = findTerminalUrlsInBufferLine(buffer, 1);
      expect(urls, hasLength(1));
      expect(urls.single.rawText, 'www.example.com/path');
      expect(urls.single.line, 1);
      expect(urls.single.uri.scheme, 'https');
      expect(urls.single.start, 'second visit '.length);
      expect(
        urls.single.end,
        'second visit '.length + 'www.example.com/path'.length,
      );

      expect(
        findTerminalUrlAtCell(buffer, CellOffset(urls.single.start, 1))
            ?.rawText,
        'www.example.com/path',
      );
      expect(findTerminalUrlInBufferLineAtColumn(buffer, 1, -1), isNull);
      expect(findTerminalUrlInBufferLineAtColumn(buffer, -1, 0), isNull);
      expect(findTerminalUrlInBufferLineAtColumn(buffer, 999, 0), isNull);
      expect(findTerminalUrlsInBufferLine(buffer, -1), isEmpty);
      expect(findTerminalUrlsInBufferLine(buffer, 999), isEmpty);
    });

    test('returns null on blank buffer lines and coordinates outside content',
        () {
      final terminal = Terminal();
      terminal.write('https://example.com');

      expect(
        findTerminalUrlAtCell(terminal.buffer, const CellOffset(0, 5)),
        isNull,
      );
      expect(
        findTerminalUrlAtCell(terminal.buffer, const CellOffset(200, 0)),
        isNull,
      );
      expect(findTerminalUrlAtTerminalCell(terminal, const CellOffset(0, 99)),
          isNull);
    });
  });

  group('review regressions', () {
    test('stops before unpunctuated CJK text after the host', () {
      final match = findFirstTerminalUrl('请访问https://example.com然后继续');
      expect(match, isNotNull);
      expect(match!.rawText, 'https://example.com');

      final www = findFirstTerminalUrl('www.example.com结束');
      expect(www, isNotNull);
      expect(www!.rawText, 'www.example.com');
      expect(www.uri.toString(), 'https://www.example.com');
    });

    test('strips markdown emphasis around a URL', () {
      final match = findFirstTerminalUrl('**https://example.com/path**');
      expect(match, isNotNull);
      expect(match!.rawText, 'https://example.com/path');
    });

    test('does not concatenate text across tab/empty cells in buffer', () {
      final terminal = Terminal();
      terminal.write('foo\thttps://example.com/ok');
      final urls = findTerminalUrlsInBufferLine(terminal.buffer, 0);
      expect(urls, hasLength(1));
      expect(urls.single.rawText, 'https://example.com/ok');
      expect(
        findTerminalUrlAtCell(
          terminal.buffer,
          CellOffset(urls.single.start, 0),
        )?.rawText,
        'https://example.com/ok',
      );
    });

    test('does not return truncated URL from wrapped buffer line', () {
      final terminal = Terminal();
      terminal.resize(30, 10);
      terminal.write('https://example.com/very/long/path/that/keeps/going');
      expect(terminal.buffer.lines.length, greaterThan(1));
      expect(terminal.buffer.lines[1].isWrapped, isTrue);
      expect(findTerminalUrlsInBufferLine(terminal.buffer, 0), isEmpty);
    });
  });
}
