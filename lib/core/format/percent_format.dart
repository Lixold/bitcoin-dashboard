import 'package:intl/intl.dart';

/// Percentages and the thresholds they are read against.
///
/// These two live here rather than with the network statement that wrote
/// them first, because both statements on the price screen need the
/// identical thing: a share at one decimal, and a threshold as the whole
/// number the issue writes it as. Two definitions of "a percentage in
/// this app" would drift the first time one of them gained a digit.
///
/// The formatters that *are* network copy — the two-decimal evidence
/// figure, the distance-to-threshold note — stay in
/// `features/network/presentation/share_format.dart`. Nothing outside
/// that statement asks for them.

/// A share, at one decimal.
///
/// The headline figures are read at a glance and compared against
/// thresholds written as whole numbers, so a second decimal adds noise
/// without adding meaning.
String formatPercent(String locale, double value) =>
    NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: 1,
    ).format(value);

/// A threshold as it is written in an issue's matrix: a whole number.
String formatThreshold(String locale, double value) =>
    NumberFormat.decimalPattern(locale).format(value);

/// A change, at one decimal, with the sign a reader needs to know which
/// way it went.
///
/// **The minus is U+2212, not a hyphen.** The hyphen is a word-breaking
/// character and renders narrower than the plus it has to line up with;
/// at the display size the figure is set in, the difference is visible.
/// `intl` emits the locale's own minus, so the sign is normalised here
/// rather than trusted.
///
/// Exactly zero takes no sign. "+0.0 %" and "−0.0 %" both claim a
/// direction the figure does not have.
String formatSignedPercent(String locale, double value) {
  final formatted = formatPercent(locale, value.abs());
  if (value > 0) return '+$formatted';
  if (value < 0) return '−$formatted';
  return formatted;
}

/// A change over a range, with its sign: one decimal below 1,000 %, whole
/// and grouped from there (#228).
///
/// The long-range series climbs by some +55 million per cent, and a
/// decimal on that is noise — `+55,289,974.6 %` reads as a typo for the
/// figure it is. The rule is the same on every range, so a short range
/// that ever crossed it would read the same way.
///
/// **The boundary is on the figure as it would be written.** 999.96 would
/// round to `+1,000.0` at one decimal, so it is already written whole:
/// `+1,000.0 %` would claim the decimal the rule exists to drop.
String formatSignedChangePercent(String locale, double value) =>
    changeIsWrittenWhole(value)
    ? formatSignedWholePercent(locale, value)
    : formatSignedPercent(locale, value);

/// Whether [formatSignedChangePercent] writes [value] as a whole percent.
bool changeIsWrittenWhole(double value) =>
    (value.abs() * 10).round() >= wholeChangePercentFrom * 10;

/// The change, in percent, from which [formatSignedChangePercent] drops the
/// decimal — in either direction.
const double wholeChangePercentFrom = 1000;

/// A distance in whole percent, with its sign — the 200-week statement's
/// figure (#35), where a decimal would claim a precision a four-year mean
/// does not have.
///
/// The same rules as [formatSignedPercent]: the minus is U+2212, and a
/// figure that rounds to zero takes no sign. A distance of −0.4 % reads
/// "0", not "−0" — the band beside it still says which side it is on.
String formatSignedWholePercent(String locale, double value) {
  final rounded = value.round();
  final formatted = NumberFormat.decimalPattern(locale).format(rounded.abs());
  if (rounded > 0) return '+$formatted';
  if (rounded < 0) return '−$formatted';
  return formatted;
}
