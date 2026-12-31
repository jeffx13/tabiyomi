import 'package:mangayomi/eval/aidoku/setting.dart' show textsOf;
import 'package:mangayomi/eval/model/filter.dart' as m_filter;
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart';

AidokuFilter aidokuFilterOf(Map<String, dynamic> json) {
  final kind = json['type'] as String? ?? 'text';
  final title = json['title'] as String?;
  final fallback = json['default'];
  return AidokuFilter(
    id: json['id'] as String? ?? title ?? kind,
    title: title,
    kind: kind,
    text: json[kind == 'check' ? 'name' : 'text'] as String?,
    options: textsOf(json['options']) ?? const [],
    ids: textsOf(json['ids']),
    canExclude: json['canExclude'] as bool? ?? false,
    selected: kind == 'select' ? fallback?.toString() : null,
    included: fallback is List ? textsOf(fallback) : null,
    sortIndex: fallback is Map ? (fallback['index'] as num?)?.toInt() : null,
    sortAscending: fallback is Map && fallback['ascending'] == true,
    checked: fallback is bool ? fallback : null,
  );
}

m_filter.FilterList appFiltersOf(List<AidokuFilter> filters) =>
    m_filter.FilterList([for (final filter in filters) ?_appFilterOf(filter)]);

Object? _appFilterOf(AidokuFilter filter) {
  final AidokuFilter(:id, :options, :canExclude) = filter;
  final title = filter.title?.isNotEmpty == true ? filter.title! : id;
  final ids = filter.ids ?? const [];
  String idAt(int i) => i < ids.length ? ids[i] : options[i];

  switch (filter.kind) {
    case 'select':
      final at = switch (filter.selected) {
        null => 0,
        final id when ids.contains(id) => ids.indexOf(id),
        final name when options.contains(name) => options.indexOf(name),
        final number => int.tryParse(number) ?? 0,
      };
      return m_filter.SelectFilter(
        id,
        title,
        at.clamp(0, options.isEmpty ? 0 : options.length - 1),
        [
          for (var i = 0; i < options.length; i++)
            m_filter.SelectFilterOption(options[i], idAt(i), 'SelectOption'),
        ],
        'SelectFilter',
      );
    case 'multi-select':
      bool among(List<String>? all, int i) =>
          all != null && (all.contains(idAt(i)) || all.contains(options[i]));
      return m_filter.GroupFilter(id, title, [
        for (var i = 0; i < options.length; i++)
          canExclude
              ? m_filter.TriStateFilter(
                  id,
                  options[i],
                  idAt(i),
                  'TriState',
                  state: among(filter.included, i)
                      ? 1
                      : among(filter.excluded, i)
                      ? 2
                      : 0,
                )
              : m_filter.CheckBoxFilter(
                  id,
                  options[i],
                  idAt(i),
                  'CheckBox',
                  state: among(filter.included, i),
                ),
      ], 'GroupFilter');
    case 'check':
      final name = filter.text?.isNotEmpty == true ? filter.text! : title;
      final checked = filter.checked ?? false;
      return canExclude
          ? m_filter.TriStateFilter(
              id,
              name,
              id,
              'TriState',
              state: checked ? 1 : 0,
            )
          : m_filter.CheckBoxFilter(
              id,
              name,
              id,
              'CheckBoxFilter',
              state: checked,
            );
    case 'sort':
      return m_filter.SortFilter(
        id,
        title,
        m_filter.SortState(
          filter.sortIndex ?? 0,
          filter.sortAscending,
          'SortState',
        ),
        [
          for (final option in options)
            m_filter.SelectFilterOption(option, option, 'SelectOption'),
        ],
        'SortFilter',
      );
    case 'note':
      return m_filter.HeaderFilter(
        filter.text ?? filter.title ?? '',
        'HeaderFilter',
        type: id,
      );
    case 'range':
      return null;
    default:
      return m_filter.TextFilter(id, title, 'TextFilter', state: '');
  }
}

List<AidokuFilterValue> aidokuValuesOf(List<dynamic> filters) => [
  for (final filter in filters) ?_valueOf(filter),
];

AidokuFilterValue? _valueOf(dynamic filter) {
  switch (filter) {
    case m_filter.SelectFilter(:final type!, :final state, :final values):
      final value = state >= 0 && state < values.length
          ? (values[state] as m_filter.SelectFilterOption).value
          : '';
      return value.isEmpty
          ? null
          : AidokuFilterValue.select(id: type, value: value);
    case m_filter.GroupFilter(:final type!, :final state):
      final included = <String>[], excluded = <String>[];
      for (final item in state) {
        switch (item) {
          case m_filter.TriStateFilter(state: 1, :final value) ||
              m_filter.CheckBoxFilter(state: true, :final value):
            included.add(value);
          case m_filter.TriStateFilter(state: 2, :final value):
            excluded.add(value);
        }
      }
      return included.isEmpty && excluded.isEmpty
          ? null
          : AidokuFilterValue.multiSelect(
              id: type,
              included: included,
              excluded: excluded,
            );
    case m_filter.CheckBoxFilter(:final type!, :final state):
      return AidokuFilterValue.check(id: type, value: state ? 1 : 0);
    case m_filter.TriStateFilter(:final type!, :final state):
      return state == 0
          ? null
          : AidokuFilterValue.check(id: type, value: state == 1 ? 1 : -1);
    case m_filter.SortFilter(:final type!, :final state):
      return AidokuFilterValue.sort(
        id: type,
        index: state.index,
        ascending: state.ascending,
      );
    case m_filter.TextFilter(:final type!, :final state):
      final text = state.trim();
      return text.isEmpty
          ? null
          : AidokuFilterValue.text(id: type, value: text);
  }
  return null;
}
