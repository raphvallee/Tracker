import 'package:isar_community/isar.dart';

part 'id_mark.g.dart';

/// The highest id of one kind of record that was ever given up, so it is
/// never handed out again. Its own id says which kind (see `RecordIds`).
@collection
class IdMark {
  IdMark({this.id = 0, this.last = 0});

  Id id;
  int last;
}

/// The first id of each kind that no record has had; the ones above it are
/// free too.
typedef FreeIds = ({int exercise, int gym, int split});
