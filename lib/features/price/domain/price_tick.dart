/// Where a live price came from (#134).
///
/// Binance is asked first; mempool.space answers when Binance cannot. The
/// names are proper names and read the same in every language, so they
/// live here rather than in the ARB files; the words around them do not.
enum PriceSource {
  binance('Binance', statesItsOwnTime: false),
  mempool('mempool.space', statesItsOwnTime: true);

  const PriceSource(this.displayName, {required this.statesItsOwnTime});

  /// The source as the reader knows it.
  final String displayName;

  /// Whether the payload says when its price was taken.
  ///
  /// Binance answers with a price and no moment, so a tick from it is
  /// stamped when the answer arrived — live by construction, and there is
  /// no age worth stating. mempool.space aggregates exchange prices and
  /// publishes every few minutes with the moment it did so; that moment is
  /// the price's real age, and the reader is told it.
  final bool statesItsOwnTime;
}

/// One observation of a trading pair. Price comes in the quote currency
/// (USD for `BTCUSDT` on Binance); FX conversion happens in the UI layer.
class PriceTick {
  const PriceTick({
    required this.symbol,
    required this.price,
    required this.observedAt,
    required this.source,
  });

  /// Reads a Binance `ticker/price` body, stamped with [observedAt].
  ///
  /// **The moment is a parameter because it is not in the payload.**
  /// Binance answers with a symbol and a price and says nothing about
  /// when; "when" is whenever this app happened to ask. Reading the clock
  /// here would put that decision in a domain factory, where no test can
  /// reach it — the caller passes `clockProvider`'s answer instead.
  ///
  /// Normalised to UTC on the way in, so every [PriceTick] carries the
  /// same kind of instant no matter which clock produced it.
  ///
  /// Binance sends the price as a decimal string. A missing symbol, a
  /// price that is missing, not a string or not a decimal, and a price
  /// that is not a positive finite number are a [FormatException]. Like
  /// [PriceTick.fromMempoolPrices], it rejects a price that is not
  /// positive, so a `"0"` fails the tick and the provider asks
  /// mempool.space instead of rendering `$0.00` (#209).
  factory PriceTick.fromBinanceTicker(
    Map<String, dynamic> json, {
    required DateTime observedAt,
  }) {
    final symbol = json['symbol'];
    final raw = json['price'];
    final price = raw is String ? double.tryParse(raw) : null;
    // `!(price > 0)` rather than `price <= 0`: "NaN" parses, and NaN
    // compares false both ways.
    if (symbol is! String || price == null || !(price > 0) || !price.isFinite) {
      throw FormatException(
        'Binance ticker/price: expected a symbol and a positive decimal '
        'price, got symbol=$symbol price=$raw',
      );
    }
    return PriceTick(
      symbol: symbol,
      price: price,
      observedAt: observedAt.toUtc(),
      source: PriceSource.binance,
    );
  }

  /// Reads a mempool.space `/api/v1/prices` body.
  ///
  /// Only `USD` and `time` are read. `USD` is a whole number of US
  /// dollars — a true dollar price, not a stablecoin pair — so the symbol
  /// is [mempoolSymbol]. `time` is Unix seconds, and it is the moment the
  /// tick records: the price is minutes old when it arrives, and the age
  /// the screen states has to be the price's, not the request's. The other
  /// currencies stay unread; conversion goes through the same FX path for
  /// both sources.
  ///
  /// A field that is missing or not a number, or a price that is not
  /// positive, is a [FormatException], so a changed payload fails the tick
  /// rather than rendering a wrong price — a `$0.00` in the hero would read
  /// as a price.
  factory PriceTick.fromMempoolPrices(Map<String, dynamic> json) {
    final usd = json['USD'];
    final time = json['time'];
    if (usd is! num || time is! int || usd <= 0) {
      throw FormatException(
        'mempool.space /api/v1/prices: expected a positive numeric USD and '
        'an integer time, got USD=$usd time=$time',
      );
    }
    return PriceTick(
      symbol: mempoolSymbol,
      price: usd.toDouble(),
      observedAt: DateTime.fromMillisecondsSinceEpoch(
        time * Duration.millisecondsPerSecond,
        isUtc: true,
      ),
      source: PriceSource.mempool,
    );
  }

  /// The pair a mempool.space tick is quoted in.
  static const String mempoolSymbol = 'BTCUSD';

  static const String _base = 'BTC';

  final String symbol;
  final double price;

  /// Which source answered for this observation.
  final PriceSource source;

  /// The currency [price] is quoted in, as an ISO 4217 code.
  ///
  /// Derived from the pair rather than stored: Binance names the pair and
  /// says nothing about currencies, so the quote currency is whatever the
  /// symbol's tail says it is. `USDT` reports as `USD` — it is a dollar
  /// stablecoin, and `intl` has no symbol for the token itself, so a
  /// reader would be shown the letters `USDT` in front of a price that is
  /// dollars in every way that matters to them.
  ///
  /// An unrecognised pair reports its tail unchanged. That renders as the
  /// code rather than a symbol, which is the honest outcome: better a
  /// price labelled with letters nobody expected than one labelled with
  /// the wrong symbol.
  String get quoteCurrency => quoteCurrencyOf(symbol);

  /// The pair as written for a reader: `BTC/USDT`, `BTC/USD`.
  ///
  /// Unlike [quoteCurrency] this keeps `USDT` as it is. The currency
  /// symbol in front of the amount answers "which money", where USDT and
  /// USD are the same; the pair answers "which market", where they are not.
  String get pair {
    final quote = symbol.startsWith(_base)
        ? symbol.substring(_base.length)
        : '';
    return quote.isEmpty ? symbol : '$_base/$quote';
  }

  /// Whether the pair is quoted in the dollar stablecoin rather than in
  /// dollars — the case where [quoteCurrency] reports `USD` for a market
  /// that is not one, and the screen says so (#229).
  bool get quotesStablecoin => _quoteOf(symbol) == _stablecoin;

  static const String _stablecoin = 'USDT';

  /// [quoteCurrency] for a pair the app has not observed yet.
  ///
  /// The screen has to name a currency before the first tick arrives —
  /// the pill sits in the header from the first frame — and the pair the
  /// app asks for is known at that point even though its price is not.
  static String quoteCurrencyOf(String symbol) {
    final quote = _quoteOf(symbol);
    return quote == _stablecoin ? 'USD' : quote;
  }

  /// The pair's tail as written, or the whole symbol for one that is not a
  /// BTC pair.
  static String _quoteOf(String symbol) =>
      symbol.startsWith(_base) ? symbol.substring(_base.length) : symbol;

  /// When this price was observed, in UTC: the moment the Binance answer
  /// arrived, or the moment mempool.space says it took the price.
  final DateTime observedAt;

  /// How old the price is at [now], never negative.
  ///
  /// A device clock a little behind mempool.space's would otherwise make a
  /// fresh price read as taken in the future.
  Duration ageAt(DateTime now) {
    final age = now.difference(observedAt);
    return age.isNegative ? Duration.zero : age;
  }
}
