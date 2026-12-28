import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/fuzzy_search.dart';

/// What the name of a new exercise says about it. Empty where it says
/// nothing: a wrong guess costs more than a row left to fill in.
class NameReading {
  const NameReading({
    this.movements = const [],
    this.primary = const {},
    this.secondary = const {},
    this.equipment = const {},
    this.timed = false,
    this.from,
    this.similar,
    this.understood = const {},
  });

  final List<MovementPattern> movements;
  final Set<Muscle> primary;
  final Set<Muscle> secondary;
  final Set<Equipment> equipment;
  final bool timed;

  /// The one exercise all of this is copied from; null when several agree.
  final Exercise? from;

  /// One that may be the exercise being named, called a little differently.
  final Exercise? similar;

  /// The places, among [nameWords], of the words that were understood.
  final Set<int> understood;
}

final _wordInName = RegExp('[A-Za-z0-9]+');

/// The words of a name as [ExerciseNames] reads them, where they stand in it.
Iterable<RegExpMatch> nameWords(String name) => _wordInName.allMatches(name);

/// A search that found nothing, as the name of a new exercise: "zercher
/// squat" is "Zercher Squat". One with a capital is left as it was typed.
String nameFromSearch(String search) {
  final typed = search.trim();
  if (typed != typed.toLowerCase()) return typed;
  return typed.replaceAllMapped(
    RegExp(r'(^|[\s-])(\S)'),
    (start) => '${start[1]}${start[2]!.toUpperCase()}',
  );
}

/// Reads the name of a new exercise with the words of the ones there are, and
/// of the movements. "Paused dumbbell row" ends in "row", as "Dumbbell Row"
/// does: what the exercises that end the same way agree on is what it is.
class ExerciseNames {
  ExerciseNames(Iterable<Exercise> library)
    : _known = [
        for (final exercise in library) _Known.exercise(exercise),
        for (final movement in MovementPattern.values)
          _Known.movement(movement),
      ] {
    for (final known in _known) {
      for (final word in known.words) {
        _uses[word] = (_uses[word] ?? 0) + 1;
      }
    }
  }

  final List<_Known> _known;

  /// Every word there is, and how many names have it.
  final Map<String, int> _uses = {};

  late final Set<String> _kinds = {for (final known in _known) known.kind};

  /// A word few names have says more than one many have.
  double _weight(String word) =>
      math.log((_known.length + 1) / (_uses[word] ?? 1));

  bool _isWord(String word) =>
      _uses.containsKey(word) || _isTool(word) || _musclesOf.containsKey(word);

  /// The words of [name], put as the known names have them: "Benchpress",
  /// "bench presses" and "bench pres" are all "bench press".
  List<_Word> _wordsOf(String name) {
    final typed = _joined([
      for (final (i, match) in nameWords(name).indexed)
        for (final word in aliasedSearchWords(match[0]!))
          _Word(_plain(word), {i}),
    ]);
    final words = <_Word>[];
    for (var i = 0; i < typed.length; i++) {
      final one = typed[i];
      // "Pull down", "dead lift".
      final both = i + 1 < typed.length ? one.and(typed[i + 1], '') : null;
      if (both != null && _uses.containsKey(both.text)) {
        words.add(both);
        i++;
      } else {
        for (final text in _meant(one.text)) {
          words.add(_Word(text, one.at));
        }
      }
    }
    return words;
  }

  /// What a typed word stands for. One nobody uses can be two written as one
  /// ("pushup"), one still being typed or one with a typo; else it is itself.
  List<String> _meant(String typed) {
    if (_isWord(typed)) return [typed];
    for (var i = 2; i <= typed.length - 2; i++) {
      final first = typed.substring(0, i);
      final second = typed.substring(i);
      if (_uses.containsKey(first) && _uses.containsKey(second)) {
        return [first, second];
      }
    }
    String? best;
    for (final MapEntry(key: word, value: uses) in _uses.entries) {
      final fits =
          typed.length >= 4 && word.startsWith(typed) ||
          typed.length >= 5 && editDistance(typed, word, 1) == 1;
      if (fits && (best == null || uses > _uses[best]!)) best = word;
    }
    return [best ?? typed];
  }

  NameReading read(String name) {
    final words = _wordsOf(name);
    final typed = {for (final word in words) word.text};
    // "Incline bench" leaves the press out.
    if (typed.contains('bench') && _kindOf(typed) == null) typed.add('press');
    final equipment = {for (final word in typed) ?_equipmentOf[word]};
    final understood = {...typed.where(_isTool)};
    NameReading said({
      Iterable<MovementPattern> movements = const [],
      Set<Muscle> primary = const {},
      Set<Muscle> secondary = const {},
      Set<Equipment> usual = const {},
      bool timed = false,
      Exercise? from,
      Exercise? similar,
    }) => NameReading(
      movements: [...movements],
      primary: primary,
      secondary: secondary.difference(primary),
      equipment: equipment.isEmpty ? usual : equipment,
      timed: timed,
      from: from,
      similar: similar,
      understood: {
        for (final word in words)
          if (understood.contains(word.text)) ...word.at,
      },
    );

    final muscles = {
      for (final (i, word) in words.indexed)
        if (_musclesOf[word.text] case final its?
            // Not "chest supported" or "trap bar".
            when i + 1 == words.length ||
                !const {'supported', 'bar'}.contains(words[i + 1].text))
          word.text: its,
    };
    final alike = _alike(typed, equipment, {
      for (final its in muscles.values) ...its,
    });
    if (alike.isEmpty) {
      // "Lat prayer": no telling what it is, only what it is for.
      if (muscles.length != 1) return said();
      understood.addAll(muscles.keys);
      return said(primary: {muscles.values.single.first});
    }

    final shared = {
      for (final known in alike) ...known.words.where(typed.contains),
    };
    understood.addAll(shared);
    final movements = _agreed(alike, (known) => known.movements, 0.6);
    var primary = _agreed(alike, (known) => known.primary, 0.6);
    if (primary.isEmpty) primary = musclesWorkedBy(movements).primary;
    var secondary = _agreed(alike, (known) => known.secondary, 0.6);
    for (final MapEntry(key: word, value: its) in muscles.entries) {
      if (shared.contains(word)) continue;
      understood.add(word);
      // "Rear delt row": a row for a muscle no other row is for.
      if (muscles.length == 1 && !primary.any(its.contains)) {
        secondary = {...primary, ...secondary};
        primary = {its.first};
      }
    }
    return said(
      movements: movements,
      primary: primary,
      secondary: secondary,
      usual: _agreed(alike, (known) => known.equipment, 0.8),
      timed: alike.every((known) => known.timed),
      from: alike.length == 1 ? alike.single.exercise : null,
      similar: alike
          .where((known) => known.isNearly(typed))
          .firstOrNull
          ?.exercise,
    );
  }

  /// The last word that ends other names too: "Squat, paused" is a squat.
  String? _kindOf(Set<String> typed) =>
      typed.where((word) => _kinds.contains(word) && !_isTool(word)).lastOrNull;

  /// The known names that say what one with the words [typed] is; none when
  /// they do not agree on it.
  List<_Known> _alike(
    Set<String> typed,
    Set<Equipment> equipment,
    Set<Muscle> muscles,
  ) {
    final kind = _kindOf(typed);
    var alike = _bestOf([
      for (final known in _known)
        if (kind == null || known.kind == kind) known,
    ], (known) => known.pointsFor(typed, _weight));
    alike = _orAll(alike, (known) => known.primary.any(muscles.contains));
    final shared = {
      for (final known in alike) ...known.words.where(typed.contains),
    }..removeWhere(_isTool);
    // Without a kind one word is not enough: "Hammer" may become anything.
    // Nor is the kind alone when the name says it is for another part.
    if (shared.length < 2 && (kind == null || typed.any(_elsewhere.contains))) {
      return const [];
    }

    // One whose every word was typed is what the rest of the name changes.
    alike = _orAll(alike, (known) => typed.containsAll(known.words));
    bool usesIt(_Known known) => known.equipment.any(equipment.contains);
    var movements = _agreed(alike, (known) => known.movements, 0.6);
    if (alike.length > 1 && movements.isEmpty) {
      alike = [...alike.where(usesIt)];
      movements = _agreed(alike, (known) => known.movements, 0.6);
      if (alike.length < 2 || movements.isEmpty) return const [];
    }
    alike = _orAll(alike, (known) => known.movements.any(movements.contains));
    alike = _orAll(alike, usesIt);
    // An exercise says more than the movement of the same name.
    return _orAll(alike, (known) => known.exercise != null);
  }
}

/// A word of a name, and its places in the name as it was typed.
class _Word {
  const _Word(this.text, [this.at = const {}]);

  final String text;
  final Set<int> at;

  _Word and(_Word next, String between) =>
      _Word('$text$between${next.text}', {...at, ...next.at});
}

/// A name whose meaning is known: an exercise's, or a movement's.
class _Known {
  _Known.exercise(Exercise this.exercise)
    : words = _wordsIn(exercise.title),
      movements = exercise.movementPatterns,
      primary = exercise.primaryMuscle,
      secondary = exercise.secondaryMuscle ?? const [],
      equipment = exercise.equipment,
      timed = exercise.timed;

  _Known.movement(MovementPattern movement)
    : exercise = null,
      words = _wordsIn(movement.label),
      movements = [movement],
      primary = movement.primary,
      secondary = movement.secondary,
      equipment = const [],
      timed = false;

  static Set<String> _wordsIn(String name) => {
    for (final word in _joined([
      for (final word in searchWords(name)) _Word(_plain(word)),
    ]))
      word.text,
  };

  final Exercise? exercise;
  final Set<String> words;
  final List<MovementPattern> movements;
  final List<Muscle> primary;
  final List<Muscle> secondary;
  final List<Equipment> equipment;
  final bool timed;

  /// The word that says what it is: "row" in "Dumbbell Row".
  late final String kind =
      words.where((word) => !_isTool(word)).lastOrNull ??
      words.lastOrNull ??
      '';

  /// How much of it is in [typed], leaving out what it is done on.
  double pointsFor(Set<String> typed, double Function(String) weight) =>
      words.fold(
        0,
        (sum, word) =>
            typed.contains(word) && !_isTool(word) ? sum + weight(word) : sum,
      );

  /// Whether [typed] says nothing it does not, and most of what it does.
  bool isNearly(Set<String> typed) =>
      typed.every(
        (word) =>
            words.contains(word) ||
            equipment.any((e) => e.displayName.toLowerCase() == word),
      ) &&
      words.where(typed.contains).length / words.length > 0.74;
}

bool _isTool(String word) => _equipmentOf.containsKey(word);

/// The [items] with the most points.
List<T> _bestOf<T>(List<T> items, double Function(T) pointsOf) {
  final points = [for (final item in items) pointsOf(item)];
  final most = points.fold(0.0, math.max);
  return [
    for (final (i, item) in items.indexed)
      if (points[i] > most - 0.001) item,
  ];
}

/// The [items] that pass [test], or all of them when none does.
List<T> _orAll<T>(List<T> items, bool Function(T) test) {
  final passed = [...items.where(test)];
  return passed.isEmpty ? items : passed;
}

/// What at least [share] of [alike] have in what [of] gives.
Set<T> _agreed<T>(
  List<_Known> alike,
  Iterable<T> Function(_Known) of,
  double share,
) {
  final votes = <T, int>{};
  for (final known in alike) {
    for (final value in of(known)) {
      votes[value] = (votes[value] ?? 0) + 1;
    }
  }
  return {
    for (final MapEntry(:key, :value) in votes.entries)
      if (value / alike.length >= share) key,
  };
}

/// [word] in the singular, and as most names write it.
String _plain(String word) {
  if (_sameAs[word] case final same?) return same;
  if (word.length < 3 || !word.endsWith('s') || word.endsWith('ss')) {
    return word;
  }
  final one = word.substring(0, word.length - 1);
  return RegExp(r'(ss|ch|sh|x)e$').hasMatch(one)
      ? one.substring(0, one.length - 1)
      : one;
}

/// [words] with the ones that mean something together as one: a rear delt is
/// a muscle, and the leg of "single leg" is not what is trained.
List<_Word> _joined(List<_Word> words) {
  final joined = <_Word>[];
  for (final word in words) {
    // What is left of "farmer's".
    if (word.text == 's') continue;
    final before = joined.lastOrNull;
    final both = before?.and(word, ' ');
    if (both != null && _together.hasMatch(both.text)) {
      joined.last = both;
    } else {
      joined.add(word);
    }
  }
  return joined;
}

final _together = RegExp(
  r'^(single|one|straight|stiff|bent) (leg|arm)$|^\w+ grip$'
  r'|^(front|side|rear) delt$|^lower back$|^upper chest$',
);

const _sameAs = {
  'calves': 'calf',
  'flies': 'fly',
  'flye': 'fly',
  'flyes': 'fly',
  'abductor': 'abduction',
  'adductor': 'adduction',
};

const _equipmentOf = <String, Equipment>{
  'barbell': Equipment.barbell,
  'ez': Equipment.barbell,
  'dumbbell': Equipment.dumbbell,
  'machine': Equipment.machine,
  'smith': Equipment.machine,
  'cable': Equipment.cable,
  'bodyweight': Equipment.bodyweight,
};

/// The muscles a name can say, the one it means first. "Back" and "leg" are
/// not here: a back squat and a leg press are not named for a muscle.
const _musclesOf = <String, List<Muscle>>{
  'ab': [Muscle.abdominals],
  'oblique': [Muscle.obliques],
  'bicep': [Muscle.biceps],
  'tricep': [Muscle.triceps],
  'forearm': [Muscle.forearms],
  'front delt': [Muscle.frontDelts],
  'side delt': [Muscle.sideDelts],
  'rear delt': [Muscle.rearDelts],
  'lower back': [Muscle.lowerBack],
  'lat': [Muscle.lats],
  'trap': [Muscle.traps],
  'chest': [Muscle.chest, Muscle.upperChest],
  'pec': [Muscle.chest, Muscle.upperChest],
  'upper chest': [Muscle.upperChest],
  'glute': [Muscle.glutes],
  'calf': [Muscle.gastroc, Muscle.soleus],
  'hamstring': [Muscle.hamstrings],
  'quad': [Muscle.quadriceps],
  'adduction': [Muscle.adductors],
};

/// Where a kind of exercise is not for what it is for elsewhere: a wrist or a
/// neck curl is not for the biceps.
const _elsewhere = {'hip', 'knee', 'neck', 'wrist', 'ankle'};
