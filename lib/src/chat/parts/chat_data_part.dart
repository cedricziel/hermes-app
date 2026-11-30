import 'dart:math' as math;

import '../page_link.dart';

/// Sends a chosen option's label as a prompt; true once the chat accepted it.
typedef ChatPartSend = Future<bool> Function(String label);

/// The most characters any one string of a structured result may hold.
const int kChatDataPartMaxStringLength = 2000;

/// The most facts a card or a facts part may list.
const int kChatDataPartMaxFacts = 20;

/// The most columns a table may name.
const int kChatDataPartMaxColumns = 8;

/// The most rows a table may list.
const int kChatDataPartMaxRows = 100;

/// The most choices an options part may offer.
const int kChatDataPartMaxOptions = 20;

/// The most steps a progress part may list.
const int kChatDataPartMaxSteps = 12;

/// A piece of structured UI a tool result carried in its `ui` object.
///
/// The model is plain data: nothing here fetches, evals or stores anything.
/// [parse] is strict on purpose. A payload that breaks the contract is not
/// repaired, it is rejected, so the caller falls back to the tool card the app
/// already draws.
sealed class ChatDataPart {
  const ChatDataPart();

  /// The `type` the payload names.
  String get type;

  /// Reads [json] as one part, or null for anything that does not fit the
  /// contract exactly. Never throws.
  static ChatDataPart? parse(Object? json) {
    try {
      return _parse(json);
    } on _Invalid {
      return null;
    }
  }

  static ChatDataPart _parse(Object? json) {
    final map = _map(json) ?? _bad();
    final type = map['type'];
    if (type is! String) _bad();
    return switch (type) {
      'card' => ChatCardPart(
        title: _text(map['title']),
        body: _text(map['body']),
        facts: _facts(map['facts']),
        link: map['link'] == null ? null : _link(map['link']),
      ),
      'facts' => ChatFactsPart(rows: _facts(map['rows'])),
      'table' => _table(map),
      'options' => _options(map),
      'progress' => _progress(map),
      'link' => ChatLinkPart(link: _link(map)),
      _ => _bad(),
    };
  }
}

/// One label and value of a card or a facts part.
class ChatDataFact {
  const ChatDataFact({this.label = '', this.value = ''});

  final String label;
  final String value;
}

/// One choice of an options part.
class ChatDataOption {
  const ChatDataOption({this.id = '', this.label = '', this.description = ''});

  final String id;
  final String label;
  final String description;
}

/// Where a progress part's step stands.
enum ChatDataStepState { done, active, pending }

/// One step of a progress part.
class ChatDataStep {
  const ChatDataStep({this.label = '', this.state = ChatDataStepState.pending});

  final String label;
  final ChatDataStepState state;
}

/// A URL a part carries. [page] decides whether the app may open it; the
/// address itself is only ever shown through [PageLink]'s safe labels.
class ChatDataLink {
  const ChatDataLink({this.url = '', this.title = '', this.description = ''});

  final String url;
  final String title;
  final String description;

  PageLink get page => PageLink.parse(url);
}

/// A titled body with optional facts and a link.
class ChatCardPart extends ChatDataPart {
  const ChatCardPart({
    this.title = '',
    this.body = '',
    this.facts = const [],
    this.link,
  });

  final String title;
  final String body;
  final List<ChatDataFact> facts;
  final ChatDataLink? link;

  @override
  String get type => 'card';

  bool get isEmpty =>
      title.isEmpty && body.isEmpty && facts.isEmpty && link == null;
}

/// A list of label/value rows.
class ChatFactsPart extends ChatDataPart {
  const ChatFactsPart({this.rows = const []});

  final List<ChatDataFact> rows;

  @override
  String get type => 'facts';
}

/// A table with an optional header and rows of strings.
class ChatTablePart extends ChatDataPart {
  const ChatTablePart({this.columns = const [], this.rows = const []});

  final List<String> columns;
  final List<List<String>> rows;

  @override
  String get type => 'table';

  /// The width the table needs, from its header or its widest row.
  int get width => math.max(
    columns.length,
    rows.fold(0, (widest, row) => math.max(widest, row.length)),
  );

  bool get isEmpty => width == 0;
}

/// A question with a bounded list of choices.
class ChatOptionsPart extends ChatDataPart {
  const ChatOptionsPart({this.prompt = '', this.options = const []});

  final String prompt;
  final List<ChatDataOption> options;

  @override
  String get type => 'options';

  bool get isEmpty => prompt.isEmpty && options.isEmpty;
}

/// A labelled percentage with optional steps.
class ChatProgressPart extends ChatDataPart {
  const ChatProgressPart({
    this.label = '',
    this.percent,
    this.steps = const [],
  });

  final String label;

  /// 0 to 100, as the payload stated it.
  final num? percent;
  final List<ChatDataStep> steps;

  @override
  String get type => 'progress';

  bool get isEmpty => label.isEmpty && percent == null && steps.isEmpty;

  /// [percent] as the 0 to 1 fraction a progress bar takes.
  double? get fraction {
    final percent = this.percent;
    if (percent == null) return null;
    return percent.clamp(0, 100) / 100;
  }
}

/// A single page address, a title and a description.
class ChatLinkPart extends ChatDataPart {
  const ChatLinkPart({this.link = const ChatDataLink()});

  final ChatDataLink link;

  @override
  String get type => 'link';

  bool get isEmpty =>
      link.url.isEmpty && link.title.isEmpty && link.description.isEmpty;
}

class _Invalid implements Exception {
  const _Invalid();
}

Never _bad() => throw const _Invalid();

Map<String, Object?>? _map(Object? value) {
  if (value == null) return null;
  if (value is! Map) _bad();
  final out = <String, Object?>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) _bad();
    out[key] = entry.value;
  }
  return out;
}

/// A string field: absent is empty, another type or an over-long value is
/// invalid.
String _text(Object? value) {
  if (value == null) return '';
  if (value is! String || value.runes.length > kChatDataPartMaxStringLength) {
    _bad();
  }
  return value;
}

List<ChatDataFact> _facts(Object? value) {
  if (value == null) return const [];
  if (value is! List || value.length > kChatDataPartMaxFacts) _bad();
  return [
    for (final row in value)
      switch (row) {
        Map() => ChatDataFact(
          label: _text(row['label']),
          value: _text(row['value']),
        ),
        _ => _bad(),
      },
  ];
}

ChatDataLink _link(Object? value) {
  final map = _map(value) ?? _bad();
  return ChatDataLink(
    url: _text(map['url']),
    title: _text(map['title']),
    description: _text(map['description']),
  );
}

ChatTablePart _table(Map<String, Object?> map) {
  final columns = map['columns'];
  if (columns != null) {
    if (columns is! List || columns.length > kChatDataPartMaxColumns) _bad();
    if (columns.any((column) => column is! String)) _bad();
  }
  final rows = map['rows'];
  if (rows != null) {
    if (rows is! List || rows.length > kChatDataPartMaxRows) _bad();
    for (final row in rows) {
      if (row is! List || row.length > kChatDataPartMaxColumns) _bad();
      if (row.any((cell) => cell is! String)) _bad();
    }
  }
  return ChatTablePart(
    columns: [for (final column in columns as List? ?? const []) _text(column)],
    rows: [
      for (final row in rows as List? ?? const [])
        [for (final cell in row as List) _text(cell)],
    ],
  );
}

ChatOptionsPart _options(Map<String, Object?> map) {
  final options = map['options'];
  if (options != null) {
    if (options is! List || options.length > kChatDataPartMaxOptions) _bad();
    for (final option in options) {
      if (option is! Map) _bad();
    }
  }
  return ChatOptionsPart(
    prompt: _text(map['prompt']),
    options: [
      for (final option in options as List? ?? const [])
        ChatDataOption(
          id: _text((option as Map)['id']),
          label: _text(option['label']),
          description: _text(option['description']),
        ),
    ],
  );
}

ChatProgressPart _progress(Map<String, Object?> map) {
  final rawPercent = map['percent'];
  num? percent;
  if (rawPercent != null) {
    if (rawPercent is! num ||
        rawPercent.isNaN ||
        rawPercent < 0 ||
        rawPercent > 100) {
      _bad();
    }
    percent = rawPercent;
  }
  final steps = map['steps'];
  if (steps != null) {
    if (steps is! List || steps.length > kChatDataPartMaxSteps) _bad();
    for (final step in steps) {
      if (step is! Map) _bad();
      final state = step['state'];
      if (state == null) continue;
      if (state is! String || _stepState(state) == null) _bad();
    }
  }
  return ChatProgressPart(
    label: _text(map['label']),
    percent: percent,
    steps: [
      for (final step in steps as List? ?? const [])
        ChatDataStep(
          label: _text((step as Map)['label']),
          state: _stepState(step['state']) ?? ChatDataStepState.pending,
        ),
    ],
  );
}

ChatDataStepState? _stepState(Object? value) => switch (value) {
  'done' => ChatDataStepState.done,
  'active' => ChatDataStepState.active,
  'pending' => ChatDataStepState.pending,
  _ => null,
};
