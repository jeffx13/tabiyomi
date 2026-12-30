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

String _filterId(dynamic f, List<AidokuFilter> declared) {
  final type = f.type as String?;
  final name = (f.name as String?) ?? '';
  const ignoredTypes = {
    'TextFilter',
    'SelectFilter',
    'GroupFilter',
    'CheckBox',
    'CheckBoxFilter',
    'TriState',
    'SortFilter',
    'HeaderFilter',
    'SeparatorFilter',
    'SelectOption',
  };
  if (type != null && type.isNotEmpty && !ignoredTypes.contains(type)) {
    return type;
  }
  final lower = name.toLowerCase();
  for (final filter in declared) {
    if (filter.title?.toLowerCase() == lower ||
        filter.id.toLowerCase() == lower) {
      return filter.id;
    }
  }
  if (lower == 'author/artist' || lower == 'author') return 'author';
  if (lower == 'artist') return 'artist';
  if (lower == 'sort') return 'sort';
  return lower;
}

List<AidokuFilterValue> aidokuValuesOf(
  List<dynamic> filters,
  List<AidokuFilter> declared,
) {
  final result = <AidokuFilterValue>[];
  for (final f in filters) {
    if (f is m_filter.SelectFilter) {
      final filterId = _filterId(f, declared);
      String val = '';
      if (f.state >= 0 && f.state < f.values.length) {
        final opt = f.values[f.state];
        if (opt is m_filter.SelectFilterOption) {
          val = opt.value;
        } else if (opt is Map) {
          val = opt['value']?.toString() ?? opt['name']?.toString() ?? '';
        } else {
          val = opt.toString();
        }
      }
      if (val.isNotEmpty) {
        result.add(AidokuFilterValue.select(id: filterId, value: val));
      }
    } else if (f is m_filter.GroupFilter) {
      final filterId = _filterId(f, declared);
      final included = <String>[];
      final excluded = <String>[];
      for (final item in f.state) {
        if (item is m_filter.TriStateFilter) {
          if (item.state == 1) {
            included.add(item.value);
          } else if (item.state == 2) {
            excluded.add(item.value);
          }
        } else if (item is m_filter.CheckBoxFilter) {
          if (item.state == true) {
            included.add(item.value);
          }
        } else if (item is Map) {
          final typeName = item['type_name'];
          final state = item['state'];
          final value = item['value']?.toString() ?? '';
          if (typeName == 'TriState') {
            if (state == 1) included.add(value);
            if (state == 2) excluded.add(value);
          } else if (typeName == 'CheckBox' && state == true) {
            included.add(value);
          }
        }
      }
      if (included.isNotEmpty || excluded.isNotEmpty) {
        result.add(
          AidokuFilterValue.multiSelect(
            id: filterId,
            included: included,
            excluded: excluded,
          ),
        );
      }
    } else if (f is m_filter.CheckBoxFilter) {
      final filterId = _filterId(f, declared);
      result.add(AidokuFilterValue.check(id: filterId, value: f.state ? 1 : 0));
    } else if (f is m_filter.TriStateFilter) {
      final filterId = _filterId(f, declared);
      if (f.state != 0) {
        result.add(
          AidokuFilterValue.check(id: filterId, value: f.state == 1 ? 1 : -1),
        );
      }
    } else if (f is m_filter.SortFilter) {
      final filterId = _filterId(f, declared);
      result.add(
        AidokuFilterValue.sort(
          id: filterId,
          index: f.state.index,
          ascending: f.state.ascending,
        ),
      );
    } else if (f is m_filter.TextFilter) {
      final filterId = _filterId(f, declared);
      if (f.state.trim().isNotEmpty) {
        result.add(AidokuFilterValue.text(id: filterId, value: f.state.trim()));
      }
    }
  }
  return result;
}
