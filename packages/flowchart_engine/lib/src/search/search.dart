import '../model/document.dart';

enum SearchTarget { node, edge, group, lane }

enum SearchField { text, note, tags, edgeLabel, edgeCondition, groupTitle, laneTitle }

/// What to look for. [types] limits node matches to those semantic types and
/// excludes every non-node match. [fields] limits which fields are searched
/// (default: all).
class SearchQuery {
  const SearchQuery(this.text, {this.types, this.fields, this.caseSensitive = false});
  final String text;
  final Set<String>? types;
  final Set<SearchField>? fields;
  final bool caseSensitive;
}

/// A hit: [start] and [end] are code-unit offsets into the field's text, for
/// highlighting.
class SearchMatch {
  const SearchMatch(this.target, this.id, this.field, this.start, this.end);
  final SearchTarget target;
  final String id;
  final SearchField field;
  final int start;
  final int end;

  @override
  String toString() => 'SearchMatch(${target.name} $id ${field.name} $start-$end)';
}

/// Finds [query] in node text, notes and tags, edge labels and conditions,
/// and group and lane titles. Results are ordered by target kind, id, field
/// and position, so they are stable and can be stepped through with
/// next/previous.
///
/// Matching is by code unit with Unicode-aware case folding from the
/// platform. It does not normalize composed and decomposed accents; a host
/// that needs that (as LifeFlow's search does) should normalize first.
List<SearchMatch> searchFlowchart(FlowchartDocument doc, SearchQuery query) {
  final q = query.text;
  if (q.isEmpty) return const [];
  final re = RegExp(RegExp.escape(q), caseSensitive: query.caseSensitive, unicode: true);
  final out = <SearchMatch>[];
  bool wants(SearchField f) => query.fields == null || query.fields!.contains(f);

  void scan(SearchTarget t, String id, SearchField f, String text) {
    if (!wants(f) || text.isEmpty) return;
    for (final m in re.allMatches(text)) {
      out.add(SearchMatch(t, id, f, m.start, m.end));
    }
  }

  for (final n in doc.nodesSorted) {
    if (query.types != null && !query.types!.contains(n.type)) continue;
    scan(SearchTarget.node, n.id, SearchField.text, n.text);
    scan(SearchTarget.node, n.id, SearchField.note, n.note);
    scan(SearchTarget.node, n.id, SearchField.tags, n.tags.join(' '));
  }
  if (query.types == null) {
    for (final e in doc.edgesSorted) {
      scan(SearchTarget.edge, e.id, SearchField.edgeLabel, e.label ?? '');
      scan(SearchTarget.edge, e.id, SearchField.edgeCondition, e.condition ?? '');
    }
    for (final g in doc.groupsSorted) {
      scan(SearchTarget.group, g.id, SearchField.groupTitle, g.title);
    }
    for (final l in doc.lanesSorted) {
      scan(SearchTarget.lane, l.id, SearchField.laneTitle, l.title);
    }
  }
  return out;
}

/// Ids of nodes whose semantic type is in [types], sorted.
List<String> nodesOfType(FlowchartDocument doc, Set<String> types) => [for (final n in doc.nodesSorted) if (types.contains(n.type)) n.id];
