import 'package:bitcoin_dashboard/features/news/domain/html_entities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('decodeHtmlEntities', () {
    test('leaves a title without entities untouched', () {
      const title = 'Bitcoin hovers below \$50K as Tesla stock slides';
      expect(decodeHtmlEntities(title), title);
    });

    test('decodes decimal and hexadecimal references', () {
      expect(decodeHtmlEntities('It&#8217;s back'), 'It’s back');
      expect(decodeHtmlEntities('It&#x2019;s back'), 'It’s back');
      expect(decodeHtmlEntities('It&#X2019;s back'), 'It’s back');
    });

    test('decodes the named entities feeds emit', () {
      expect(decodeHtmlEntities('Q&amp;A'), 'Q&A');
      expect(decodeHtmlEntities('&quot;HODL&quot;'), '"HODL"');
      expect(decodeHtmlEntities('Kurs f&auml;llt'), 'Kurs fällt');
      expect(decodeHtmlEntities('Wait&hellip;'), 'Wait…');
      expect(decodeHtmlEntities('&bdquo;Risiko&ldquo;'), '„Risiko“');
    });

    test('decodes once, never twice', () {
      expect(decodeHtmlEntities('&amp;lt;b&amp;gt;'), '&lt;b&gt;');
    });

    test('keeps what it does not know exactly as written', () {
      expect(decodeHtmlEntities('&unknown; & co'), '&unknown; & co');
      expect(decodeHtmlEntities('AT&T'), 'AT&T');
      expect(decodeHtmlEntities('&#0;'), '&#0;');
      expect(decodeHtmlEntities('&#xD800;'), '&#xD800;');
      expect(decodeHtmlEntities('&#x110000;'), '&#x110000;');
    });
  });
}
