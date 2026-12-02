/// A time of day as the phone writes it ("8:00 PM", "20:00"), kept on one
/// line: the space before "AM"/"PM" (a plain or a narrow one, by locale)
/// becomes a no-break space, so at large text "PM" never sits alone on a
/// line.
String timeOnOneLine(String formatted) =>
    formatted.replaceAll(RegExp('[ \u202f]'), '\u00a0');
