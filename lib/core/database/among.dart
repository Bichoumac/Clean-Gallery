import 'dart:convert';

import 'package:drift/drift.dart';

/// `IN` for any number of ids.
extension Among on Expression<int> {
  /// Whether this id is one of [ids].
  ///
  /// Unlike `isIn`, which binds one variable per id and fails over SQLite's
  /// 32,766 (*Select all* on a large library), it binds a single one: the
  /// list as JSON.
  Expression<bool> among(Iterable<int> ids) =>
      _Among(this, jsonEncode(ids.toList()));
}

final class _Among extends Expression<bool> {
  const _Among(this.id, this.json);

  final Expression<int> id;
  final String json;

  @override
  Precedence get precedence => Precedence.comparisonEq;

  @override
  void writeInto(GenerationContext context) {
    writeInner(context, id);
    context.buffer.write(' IN (SELECT value FROM json_each(');
    Variable.withString(json).writeInto(context);
    context.buffer.write('))');
  }
}
