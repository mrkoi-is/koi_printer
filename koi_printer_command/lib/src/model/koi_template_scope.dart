/// The scope and value selected by the template's lexical lookup rules.
class KoiTemplateValue {
  /// Records the selected scope, including missing values in explicit scopes.
  const KoiTemplateValue(this.scopeIndex, this.value);

  /// Zero is the root, positive indices are loop items, null means unresolved.
  final int? scopeIndex;

  /// Value found at the requested path.
  final Object? value;
}

/// Shared lexical resolution for expansion and binding validation.
class KoiTemplateScope {
  KoiTemplateScope._();

  /// Reads a dotted path without converting or falling back across objects.
  static Object? lookup(Object? current, Iterable<String> parts) {
    var value = current;
    for (final part in parts) {
      if (value is! Map) return null;
      value = value[part];
    }
    return value;
  }

  /// Finds the closest scope owning the first path component.
  static KoiTemplateValue resolve(
    String path,
    List<Map<String, dynamic>> scopes,
  ) {
    final parts = path.trim().split('.');
    if (parts.first == r'$root') {
      return KoiTemplateValue(0, lookup(scopes.first, parts.skip(1)));
    }
    if (parts.first == r'$parent') {
      final index = scopes.length - 2;
      return index < 0
          ? const KoiTemplateValue(null, null)
          : KoiTemplateValue(index, lookup(scopes[index], parts.skip(1)));
    }
    for (var i = scopes.length - 1; i >= 0; i--) {
      if (scopes[i].containsKey(parts.first)) {
        return KoiTemplateValue(i, lookup(scopes[i], parts));
      }
    }
    return const KoiTemplateValue(null, null);
  }
}
