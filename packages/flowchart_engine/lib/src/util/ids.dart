import 'dart:math' as math;

/// Ids are opaque, stable strings: 1 to 64 characters of `A-Z a-z 0-9 _ -`.
final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

bool isValidId(String id) => _idPattern.hasMatch(id);

/// Produces ids for new items. The host can inject its own (for example a
/// UUID source); tests use [SequentialIdGenerator].
abstract interface class IdGenerator {
  String next(String prefix);
}

/// `n1`, `n2`, ... Deterministic; for tests and examples.
class SequentialIdGenerator implements IdGenerator {
  SequentialIdGenerator([this._counter = 0]);
  int _counter;

  @override
  String next(String prefix) => '$prefix${++_counter}';
}

/// Prefix plus 12 random hex characters. Collisions are practically
/// impossible but callers that need certainty still check for existing ids.
class RandomIdGenerator implements IdGenerator {
  RandomIdGenerator([math.Random? random]) : _random = random ?? math.Random.secure();
  final math.Random _random;

  @override
  String next(String prefix) {
    final b = StringBuffer(prefix);
    for (var i = 0; i < 12; i++) {
      b.write(_random.nextInt(16).toRadixString(16));
    }
    return b.toString();
  }
}
