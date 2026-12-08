import 'dart:ui';

/// Which of the published news files the app reads.
///
/// Decision 1 of #33: one list, in the app language. German reads
/// `news-de.json`; every other language reads `news-en.json`, because
/// English is the only other language the Workers publish. There is no
/// news-language setting — switching the app language switches the list.
enum NewsLanguage {
  en,
  de;

  /// Path of the document under the CDN host.
  String get path => 'data/news-$name.json';

  /// Entry of this language's copy in the payload cache. One per file, so
  /// a language switch back and forth costs no second request.
  String get cacheKey => 'news-$name';

  /// The file for the language the app is shown in.
  static NewsLanguage forLocale(Locale locale) =>
      locale.languageCode == 'de' ? NewsLanguage.de : NewsLanguage.en;
}
