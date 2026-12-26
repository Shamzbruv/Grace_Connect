/// A first pass at common abuse and contact solicitation. Keep support
/// requests visible, including sensitive disclosures about abuse.
String? roomSafetyWarning(String input) {
  final text = input.replaceAll(RegExp(r'[\u200b-\u200f\ufeff]'), '').trim();
  if (text.length > 2000) return 'Keep messages under 2,000 characters.';
  if (RegExp(r'(https?://|www\.|\b[\w.+-]+@[\w.-]+\.\w+|(?:\d[ .()-]*){9,})',
          caseSensitive: false)
      .hasMatch(text)) {
    return 'Leave out links, phone numbers and email addresses to protect everyone’s privacy.';
  }
  if (RegExp(
          r'\b(kill yourself|go die|send (me )?nudes|i will kill you|send (me )?money)\b',
          caseSensitive: false)
      .hasMatch(text.replaceAll(RegExp(r'\s+'), ' '))) {
    return 'Threats, harassment and solicitations are not allowed in Grace Rooms.';
  }
  return null;
}
