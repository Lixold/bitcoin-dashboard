/// Fixed sizes of the app's recurring shapes — the explanation sheet, the
/// glyph beside a section's title, the loading blocks of a statement.
///
/// `AppSpacing` holds the rhythm between elements; this holds the size of
/// the elements themselves. Each value is named after what it is for, not
/// after its number, so a widget reads the role and the design system can
/// move the number in one place.
class AppSizes {
  AppSizes._();

  // -- Sheets ----------------------------------------------------------------

  /// The widest a bottom sheet grows. On a wide window it stays a column
  /// the eye can read across instead of a band across the whole screen.
  static const double sheetMaxWidth = 600;

  /// The top radius of an explanation sheet — the app's sheet vocabulary,
  /// which the pickers share.
  static const double sheetRadius = 32;

  /// The accent edge that marks a sheet as an explanation rather than as
  /// another picker.
  static const double accentEdge = 2;

  /// The length of a picker sheet's drag handle.
  static const double sheetHandleWidth = 48;

  /// The thickness of a picker sheet's drag handle; its ends are fully
  /// rounded.
  static const double sheetHandleHeight = 4;

  // -- Glyphs ----------------------------------------------------------------

  /// The glyph set in front of a section's error or unavailable title, beside
  /// a `displaySmall` line.
  static const double titleGlyph = 20;

  /// The glyph set in front of a status pill's text, beside a `monoCaption`
  /// line.
  static const double pillGlyph = 16;

  // -- Loading skeletons -----------------------------------------------------
  //
  // A skeleton holds the space of what will arrive, so these sizes follow
  // the figures they stand in for and the section does not jump when the
  // data lands.

  /// A figure line set in `displayMedium` — the statement's headline value.
  static const double skeletonFigureHeight = 36;

  /// The usual width of a headline figure.
  static const double skeletonFigureWidth = 180;

  /// A headline figure that runs short, such as a second value on its own
  /// line.
  static const double skeletonFigureWidthShort = 120;

  /// A headline figure that runs long, such as a value with a date.
  static const double skeletonFigureWidthLong = 220;

  /// A large figure set in the hero style below the headline.
  static const double skeletonHeroHeight = 56;

  /// The width of a large hero figure.
  static const double skeletonHeroWidth = 200;

  /// A meter bar or a hairline of caption text.
  static const double skeletonBarHeight = 10;

  /// One row of evidence.
  static const double skeletonRowHeight = 20;

  /// The insight sentence — two to three lines of `bodyLarge`.
  static const double skeletonInsightHeight = 72;

  /// An insight that runs to four lines.
  static const double skeletonInsightHeightTall = 96;

  /// The corner of the insight block, softer than a line's.
  static const double skeletonInsightRadius = 10;
}
