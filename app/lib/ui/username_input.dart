import 'package:flutter/services.dart';

const _accents = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n', 'ý': 'y', 'ÿ': 'y',
};

/// Transforma o que a pessoa digitou num nome de usuário válido:
/// "João Silva" -> "joao.silva" (minúsculas, sem acento, espaço vira ponto).
String toUsername(String input) {
  final b = StringBuffer();
  for (final ch in input.toLowerCase().split('')) {
    final c = _accents[ch] ?? ch;
    if (RegExp(r'[a-z0-9_.]').hasMatch(c)) {
      b.write(c);
    } else if (c == ' ' || c == '-') {
      b.write('.');
    }
  }
  final s = b.toString();
  return s.length > 32 ? s.substring(0, 32) : s;
}

/// Nome de usuário válido: 3 a 32 letras minúsculas, números, "_" ou ".".
bool isValidUsername(String s) => RegExp(r'^[a-z0-9_.]{3,32}$').hasMatch(s);

/// Campo de nome de usuário que já corrige enquanto a pessoa digita.
class UsernameFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = toUsername(newValue.text);
    if (text == newValue.text) return newValue;
    // mantém o cursor no mesmo lugar (conta só o que vinha antes dele)
    final cursor = newValue.selection.isValid ? newValue.selection.extentOffset.clamp(0, newValue.text.length) : newValue.text.length;
    final before = toUsername(newValue.text.substring(0, cursor)).length.clamp(0, text.length);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: before));
  }
}
