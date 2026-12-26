/// What a QR code says, in the forms phones understand.
sealed class CodeContent {
  const CodeContent();

  /// The text inside the code; empty while the important part is missing.
  String encode();

  /// Finds out which form [data] was made with. What would not come out the
  /// same again is plain text, so nothing gets lost.
  static CodeContent read(String data) {
    final found = data.startsWith(RegExp('https?://'))
        ? LinkContent(data)
        : WifiContent._read(data) ?? ContactContent._read(data);
    return found != null && found.encode() == data ? found : TextContent(data);
  }
}

class TextContent extends CodeContent {
  const TextContent(this.text);

  final String text;

  @override
  String encode() => text;
}

class LinkContent extends CodeContent {
  const LinkContent(this.address);

  final String address;

  @override
  String encode() {
    final link = address.trim();
    if (link.isEmpty ||
        link.contains('://') ||
        link.startsWith(RegExp('(mailto|tel|sms|geo):'))) {
      return link;
    }
    return 'https://$link';
  }
}

class WifiContent extends CodeContent {
  const WifiContent({this.name = '', this.password = '', this.hidden = false});

  final String name;

  /// Empty for an open network.
  final String password;
  final bool hidden;

  @override
  String encode() {
    if (name.isEmpty) return '';
    return [
      'WIFI:T:${password.isEmpty ? 'nopass' : 'WPA'}',
      'S:${_escape(name)}',
      if (password.isNotEmpty) 'P:${_escape(password)}',
      if (hidden) 'H:true',
      ';',
    ].join(';');
  }

  static String _escape(String text) =>
      text.replaceAllMapped(RegExp(r'[\\;,":]'), (match) => '\\${match[0]}');

  static WifiContent? _read(String data) {
    if (!data.startsWith('WIFI:')) return null;
    final fields = {
      for (final match in RegExp(
        r'([A-Z]):((?:\\.|[^\\;])*);',
        dotAll: true,
      ).allMatches(data, 5))
        match[1]!: match[2]!.replaceAllMapped(
          RegExp(r'\\(.)', dotAll: true),
          (escaped) => escaped[1]!,
        ),
    };
    return WifiContent(
      name: fields['S'] ?? '',
      password: fields['P'] ?? '',
      hidden: fields['H'] == 'true',
    );
  }
}

/// A short vCard: iPhones and Android phones both know it.
class ContactContent extends CodeContent {
  const ContactContent({this.name = '', this.phone = '', this.email = ''});

  final String name;
  final String phone;
  final String email;

  @override
  String encode() {
    final parts = [name.trim(), toPlainDigits(phone.trim()), email.trim()];
    final [name_, phone_, email_] = parts;
    final title = parts.firstWhere((part) => part.isNotEmpty, orElse: () => '');
    if (title.isEmpty) return '';
    return [
      'BEGIN:VCARD',
      'VERSION:3.0',
      if (name_.isNotEmpty) 'N:${_escape(name_)}',
      'FN:${_escape(title)}',
      if (phone_.isNotEmpty) 'TEL:${_escape(phone_)}',
      if (email_.isNotEmpty) 'EMAIL:${_escape(email_)}',
      'END:VCARD',
    ].join('\n');
  }

  static String _escape(String text) =>
      text.replaceAllMapped(RegExp(r'[\\;,]'), (match) => '\\${match[0]}');

  static ContactContent? _read(String data) {
    if (!data.startsWith('BEGIN:VCARD\n')) return null;
    final fields = <String, String>{};
    for (final line in data.split('\n')) {
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      fields[line.substring(0, colon)] = line
          .substring(colon + 1)
          .replaceAllMapped(RegExp(r'\\(.)'), (escaped) => escaped[1]!);
    }
    return ContactContent(
      name: fields['N'] ?? '',
      phone: fields['TEL'] ?? '',
      email: fields['EMAIL'] ?? '',
    );
  }
}

/// Arabic and Hindi keyboards have digits of their own; codes do not.
String toPlainDigits(String text) => String.fromCharCodes([
  for (final rune in text.runes)
    switch (rune) {
      >= 0x0660 && <= 0x0669 => rune - 0x0660 + 0x30,
      >= 0x06f0 && <= 0x06f9 => rune - 0x06f0 + 0x30,
      >= 0x0966 && <= 0x096f => rune - 0x0966 + 0x30,
      _ => rune,
    },
]);
