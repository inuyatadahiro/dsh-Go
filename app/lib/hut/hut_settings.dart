// 挂载包模式的开关：默认关，关着的时候小屋和原版完全一样。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HutEnabled extends Notifier<bool> {
  static const _key = 'hut_pack_enabled';

  @override
  bool build() {
    unawaited(_load());
    return false;
  }

  Future<void> _load() async {
    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } on Object {
      return;
    }
    final saved = prefs.getBool(_key);
    if (saved != null && ref.mounted) state = saved;
  }

  Future<void> set(bool on) async {
    state = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, on);
  }
}

final hutEnabledProvider = NotifierProvider<HutEnabled, bool>(HutEnabled.new);
