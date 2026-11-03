/// The official Omani rial sign. It isn't in Unicode yet, so it's drawn by
/// the bundled 'OmrSymbol' font on a private-use code point (U+E900); every
/// app text style falls back to that font. Arabic puts it after the amount
/// («90.000 \uE900»), English before it.
///
/// Don't use it in text that leaves the app (WhatsApp, share, copy): the
/// other side doesn't have the font — keep «ر.ع» there.
const omrSign = '\uE900';
