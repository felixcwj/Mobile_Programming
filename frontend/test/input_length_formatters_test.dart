import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetsync/widgets/input_length_formatters.dart';

void main() {
  test('mixed text and emoji respect the code point limit', () {
    const formatter = CodePointLimitFormatter(3);
    const old = TextEditingValue(text: 'a한🙂');
    expect(formatter.formatEditUpdate(TextEditingValue.empty, old), old);
    expect(formatter.formatEditUpdate(old, const TextEditingValue(text: 'a한🙂b')), old);
    const shorter = TextEditingValue(text: '한🙂');
    expect(formatter.formatEditUpdate(old, shorter), shorter);
  });

  test('activity count and per-activity limits are enforced', () {
    const formatter = ActivityListLimitFormatter();
    final ten = TextEditingValue(text: List.filled(10, '카페').join(','));
    expect(formatter.formatEditUpdate(TextEditingValue.empty, ten), ten);
    expect(formatter.formatEditUpdate(ten, TextEditingValue(text: '${ten.text}, 영화')), ten);
    final forty = TextEditingValue(text: List.filled(20, 'a한').join());
    expect(formatter.formatEditUpdate(TextEditingValue.empty, forty), forty);
    expect(formatter.formatEditUpdate(forty, TextEditingValue(text: '${forty.text}b')), forty);
  });
}
