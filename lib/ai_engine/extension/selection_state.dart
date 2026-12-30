class SelectionState {
  SelectionState();

  final Set<String> _ids = {};
  Set<String> get selectedIds => Set.unmodifiable(_ids);
  bool contains(String id) => _ids.contains(id);
  void clear() => _ids.clear();
  void selectOnly(String id) { _ids..clear()..add(id); }
  void toggle(String id) { if (!_ids.add(id)) _ids.remove(id); }
  void selectMany(Iterable<String> ids) {
    _ids..clear()..addAll(ids.where((v) => v.trim().isNotEmpty));
  }
  void removeMissing(Set<String> validIds) => _ids.removeWhere((v) => !validIds.contains(v));
  Map<String, dynamic> toJson() => {'selectedIds': _ids.toList()};
  factory SelectionState.fromJson(Map<String, dynamic> j) {
    final state = SelectionState();
    final ids = j['selectedIds'];
    if (ids is List) state.selectMany(ids.whereType<String>());
    return state;
  }
}
