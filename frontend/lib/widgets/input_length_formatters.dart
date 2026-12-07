import 'package:flutter/services.dart';

/// Extra guard for server limits measured in Unicode code points.
/// Reject over-limit edits without splitting emoji or surrogate pairs.
class CodePointLimitFormatter extends TextInputFormatter {
  const CodePointLimitFormatter(this.maxLength);
  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final count = newValue.text.runes.length;
    if (count <= maxLength || count < oldValue.text.runes.length) {
      return newValue;
    }
    return oldValue;
  }
}

/// Keep comma-separated activities within the API's 10-item, 40-code-point
/// limits. Empty segments are allowed while editing, as on submission.
class ActivityListLimitFormatter extends TextInputFormatter {
  const ActivityListLimitFormatter();

  int _overflow(String text) {
    final activities = text.split(',').map((part) => part.trim())
        .where((part) => part.isNotEmpty).toList();
    var overflow = activities.length > 10 ? activities.length - 10 : 0;
    for (final activity in activities) {
      final count = activity.runes.length;
      if (count > 40) overflow += count - 40;
    }
    return overflow;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final overflow = _overflow(newValue.text);
    if (overflow == 0 || overflow < _overflow(oldValue.text)) {
      return newValue;
    }
    return oldValue;
  }
}
