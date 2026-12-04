/// 多语言文本：要么是一句话（所有语种共用），要么是 {语种: 文本} 的映射。
///
/// 规则包写 `line: 一句话` 时所有语言都用它；
/// 写 `line: { zh: …, ja: …, en: … }` 时按当前语言取，缺就回退。
library;

class LocalizedText {
  LocalizedText._(this._plain, this._map);

  factory LocalizedText.from(Object? raw) {
    if (raw == null) return LocalizedText._('', const {});
    if (raw is String) return LocalizedText._(raw, const {});
    if (raw is Map) {
      final m = <String, String>{};
      raw.forEach((k, v) => m['$k'] = '$v');
      return LocalizedText._('', m);
    }
    return LocalizedText._('$raw', const {});
  }

  final String _plain;
  final Map<String, String> _map;

  bool get isEmpty => _plain.isEmpty && _map.isEmpty;

  /// 规则包里出现过的语种。
  Set<String> get locales => _map.keys.toSet();

  /// 按 [locale] 取文本；回退顺序：locale → 包默认 → 任意一条 → 空。
  String resolve(String locale, {String fallback = 'zh'}) {
    if (_map.isEmpty) return _plain;
    final direct = _map[locale];
    if (direct != null && direct.isNotEmpty) return direct;
    // 语言区域（zh-Hans）取主语言
    final base = locale.split('-').first;
    final byBase = _map[base];
    if (byBase != null && byBase.isNotEmpty) return byBase;
    final fb = _map[fallback];
    if (fb != null && fb.isNotEmpty) return fb;
    for (final v in _map.values) {
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  @override
  String toString() => _map.isEmpty ? _plain : _map.toString();
}
