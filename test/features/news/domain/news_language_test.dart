import 'package:bitcoin_dashboard/features/news/domain/news_language.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NewsLanguage.forLocale, decision 1 of #33', () {
    test('German reads the German file', () {
      expect(NewsLanguage.forLocale(const Locale('de')), NewsLanguage.de);
      expect(NewsLanguage.forLocale(const Locale('de', 'AT')), NewsLanguage.de);
    });

    test('every other language falls back to English', () {
      expect(NewsLanguage.forLocale(const Locale('en')), NewsLanguage.en);
      expect(NewsLanguage.forLocale(const Locale('fr')), NewsLanguage.en);
      expect(NewsLanguage.forLocale(const Locale('ja')), NewsLanguage.en);
    });
  });

  test('each language has its own file and its own cache entry', () {
    expect(NewsLanguage.en.path, 'data/news-en.json');
    expect(NewsLanguage.de.path, 'data/news-de.json');
    expect(NewsLanguage.en.cacheKey, 'news-en');
    expect(NewsLanguage.de.cacheKey, 'news-de');
  });
}
