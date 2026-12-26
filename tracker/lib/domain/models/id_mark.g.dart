// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'id_mark.dart';

// **************************************************************************
// IsarCollectionGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types, experimental_member_use

extension GetIdMarkCollection on Isar {
  IsarCollection<IdMark> get idMarks => this.collection();
}

const IdMarkSchema = CollectionSchema(
  name: r'IdMark',
  id: 8714918645273073255,
  properties: {
    r'last': PropertySchema(id: 0, name: r'last', type: IsarType.long),
  },

  estimateSize: _idMarkEstimateSize,
  serialize: _idMarkSerialize,
  deserialize: _idMarkDeserialize,
  deserializeProp: _idMarkDeserializeProp,
  idName: r'id',
  indexes: {},
  links: {},
  embeddedSchemas: {},

  getId: _idMarkGetId,
  getLinks: _idMarkGetLinks,
  attach: _idMarkAttach,
  version: '3.4.1',
);

int _idMarkEstimateSize(
  IdMark object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  return bytesCount;
}

void _idMarkSerialize(
  IdMark object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeLong(offsets[0], object.last);
}

IdMark _idMarkDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = IdMark(id: id, last: reader.readLongOrNull(offsets[0]) ?? 0);
  return object;
}

P _idMarkDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readLongOrNull(offset) ?? 0) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

Id _idMarkGetId(IdMark object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _idMarkGetLinks(IdMark object) {
  return [];
}

void _idMarkAttach(IsarCollection<dynamic> col, Id id, IdMark object) {
  object.id = id;
}

extension IdMarkQueryWhereSort on QueryBuilder<IdMark, IdMark, QWhere> {
  QueryBuilder<IdMark, IdMark, QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension IdMarkQueryWhere on QueryBuilder<IdMark, IdMark, QWhereClause> {
  QueryBuilder<IdMark, IdMark, QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(lower: id, upper: id));
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterWhereClause> idGreaterThan(
    Id id, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterWhereClause> idLessThan(
    Id id, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.between(
          lower: lowerId,
          includeLower: includeLower,
          upper: upperId,
          includeUpper: includeUpper,
        ),
      );
    });
  }
}

extension IdMarkQueryFilter on QueryBuilder<IdMark, IdMark, QFilterCondition> {
  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'id', value: value),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'id',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'id',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'id',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> lastEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'last', value: value),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> lastGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'last',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> lastLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'last',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterFilterCondition> lastBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'last',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }
}

extension IdMarkQueryObject on QueryBuilder<IdMark, IdMark, QFilterCondition> {}

extension IdMarkQueryLinks on QueryBuilder<IdMark, IdMark, QFilterCondition> {}

extension IdMarkQuerySortBy on QueryBuilder<IdMark, IdMark, QSortBy> {
  QueryBuilder<IdMark, IdMark, QAfterSortBy> sortByLast() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'last', Sort.asc);
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterSortBy> sortByLastDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'last', Sort.desc);
    });
  }
}

extension IdMarkQuerySortThenBy on QueryBuilder<IdMark, IdMark, QSortThenBy> {
  QueryBuilder<IdMark, IdMark, QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterSortBy> thenByLast() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'last', Sort.asc);
    });
  }

  QueryBuilder<IdMark, IdMark, QAfterSortBy> thenByLastDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'last', Sort.desc);
    });
  }
}

extension IdMarkQueryWhereDistinct on QueryBuilder<IdMark, IdMark, QDistinct> {
  QueryBuilder<IdMark, IdMark, QDistinct> distinctByLast() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'last');
    });
  }
}

extension IdMarkQueryProperty on QueryBuilder<IdMark, IdMark, QQueryProperty> {
  QueryBuilder<IdMark, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<IdMark, int, QQueryOperations> lastProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'last');
    });
  }
}
