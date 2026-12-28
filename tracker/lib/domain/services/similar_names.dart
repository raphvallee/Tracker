import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/services/fuzzy_search.dart';
import 'package:tracker/domain/services/split_share.dart';

/// Finds the exercise here that one from a file likely is under another name:
/// "Incline DB Press" for "Incline Dumbbell Press". Only ever used to ask,
/// never to merge without asking.
class SimilarNames {
  SimilarNames(List<Exercise> exercises)
    : _here = {for (final e in exercises) e.id: (e, _LooseName(e))};

  final Map<int, (Exercise, _LooseName)> _here;

  /// Whether [exercise] may be the one with the id [here].
  bool areAlike(int here, Exercise exercise) {
    final (mine, name) = _here[here]!;
    final other = _LooseName(exercise);
    return mine.timed == exercise.timed &&
        (other._sameWords(name) ||
            other._sameButEquipment(name) ||
            other._oneTypoFrom(name));
  }

  /// The best match for [exercise], none of [taken] and never one of the
  /// other kind; null when no name is close.
  Exercise? of(Exercise exercise, {required Set<int> taken}) {
    final name = _LooseName(exercise);
    Exercise? find(bool Function(_LooseName other) alike) {
      for (final (other, otherName) in _here.values) {
        if (other.timed == exercise.timed &&
            !taken.contains(other.id) &&
            alike(otherName)) {
          return other;
        }
      }
      return null;
    }

    return find(name._sameWords) ??
        find(name._sameButEquipment) ??
        find(name._oneTypoFrom);
  }
}

const _equipmentWords = {
  'dumbbell': Equipment.dumbbell,
  'barbell': Equipment.barbell,
  'machine': Equipment.machine,
  'bodyweight': Equipment.bodyweight,
  'cable': Equipment.cable,
};

/// A name without case, punctuation, plurals and abbreviations.
class _LooseName {
  factory _LooseName(Exercise exercise) {
    // No name a person gave: a thousand that a stranger filled with accents
    // would take half a second.
    final title = exercise.title.length > _longest ? '' : exercise.title;
    final words = <String>[
      for (final word in normalizedName(
        title,
      ).replaceAll(_apostrophes, '').replaceAll(_notInWords, ' ').split(' '))
        if (word.isNotEmpty)
          for (final meant in wordsMeantBy(word)) _singular(meant),
    ];
    final equipment = exercise.equipment.toSet();
    return _LooseName._(
      words,
      // The word for what it is done with says nothing its equipment does not.
      [
        for (final word in words)
          if (!equipment.contains(_equipmentWords[word])) word,
      ],
      equipment,
    );
  }

  _LooseName._(List<String> words, List<String> bare, this._equipment)
    : _joined = words.join(),
      _sorted = _sort(words),
      _bareJoined = bare.join(),
      _bareSorted = _sort(bare);

  static final _apostrophes = RegExp("['\u2019]");
  static final _notInWords = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// The words run together: "pull down" is "pulldown".
  final String _joined;

  /// The words in any order: "press, incline" is "incline press".
  final String _sorted;
  final String _bareJoined;
  final String _bareSorted;
  final Set<Equipment> _equipment;

  static String _sort(List<String> words) => ([...words]..sort()).join(' ');

  static String _singular(String word) =>
      word.length > 3 && word.endsWith('s') && !word.endsWith('ss')
      ? word.substring(0, word.length - 1)
      : word;

  bool _sameWords(_LooseName other) =>
      _joined.isNotEmpty &&
      (_joined == other._joined || _sorted == other._sorted);

  bool _sameButEquipment(_LooseName other) =>
      _bareJoined.isNotEmpty &&
      (_bareJoined == other._bareJoined || _bareSorted == other._bareSorted) &&
      _equipment.length == other._equipment.length &&
      _equipment.containsAll(other._equipment);

  /// One letter added, left out, changed or swapped with the next. Numbers
  /// tell two exercises apart, and so does a letter of a short name. Every
  /// name is held against every other one, so this reads each only once, which
  /// [editDistance] does not.
  bool _oneTypoFrom(_LooseName other) {
    final (long, short) = _joined.length >= other._joined.length
        ? (_joined, other._joined)
        : (other._joined, _joined);
    if (short.length < 6 || long.length - short.length > 1) return false;
    var start = 0;
    while (start < short.length && long[start] == short[start]) {
      start++;
    }
    var end = 0;
    while (end < short.length - start &&
        long[long.length - 1 - end] == short[short.length - 1 - end]) {
      end++;
    }
    final from = long.substring(start, long.length - end);
    final to = short.substring(start, short.length - end);
    final near =
        from.length <= 1 ||
        from.length == 2 &&
            to.length == 2 &&
            from[0] == to[1] &&
            from[1] == to[0];
    return near && !from.contains(_digit) && !to.contains(_digit);
  }

  static const _longest = 120;
  static final _digit = RegExp(r'\d');
}
