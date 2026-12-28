// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'exercise.dart';

// **************************************************************************
// IsarCollectionGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types, experimental_member_use

extension GetExerciseCollection on Isar {
  IsarCollection<Exercise> get exercises => this.collection();
}

const ExerciseSchema = CollectionSchema(
  name: r'Exercise',
  id: 2972066467915231902,
  properties: {
    r'description': PropertySchema(
      id: 0,
      name: r'description',
      type: IsarType.string,
    ),
    r'equipment': PropertySchema(
      id: 1,
      name: r'equipment',
      type: IsarType.byteList,
      enumMap: _ExerciseequipmentEnumValueMap,
    ),
    r'machines': PropertySchema(
      id: 2,
      name: r'machines',
      type: IsarType.objectList,

      target: r'ExerciseMachine',
    ),
    r'movementPatterns': PropertySchema(
      id: 3,
      name: r'movementPatterns',
      type: IsarType.stringList,
      enumMap: _ExercisemovementPatternsEnumValueMap,
    ),
    r'primaryMuscle': PropertySchema(
      id: 4,
      name: r'primaryMuscle',
      type: IsarType.byteList,
      enumMap: _ExerciseprimaryMuscleEnumValueMap,
    ),
    r'secondaryMuscle': PropertySchema(
      id: 5,
      name: r'secondaryMuscle',
      type: IsarType.byteList,
      enumMap: _ExercisesecondaryMuscleEnumValueMap,
    ),
    r'timed': PropertySchema(id: 6, name: r'timed', type: IsarType.bool),
    r'title': PropertySchema(id: 7, name: r'title', type: IsarType.string),
    r'variants': PropertySchema(
      id: 8,
      name: r'variants',
      type: IsarType.objectList,

      target: r'ExerciseVariant',
    ),
  },

  estimateSize: _exerciseEstimateSize,
  serialize: _exerciseSerialize,
  deserialize: _exerciseDeserialize,
  deserializeProp: _exerciseDeserializeProp,
  idName: r'id',
  indexes: {},
  links: {},
  embeddedSchemas: {
    r'ExerciseMachine': ExerciseMachineSchema,
    r'ExerciseVariant': ExerciseVariantSchema,
  },

  getId: _exerciseGetId,
  getLinks: _exerciseGetLinks,
  attach: _exerciseAttach,
  version: '3.4.1',
);

int _exerciseEstimateSize(
  Exercise object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  {
    final value = object.description;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.equipment.length;
  bytesCount += 3 + object.machines.length * 3;
  {
    final offsets = allOffsets[ExerciseMachine]!;
    for (var i = 0; i < object.machines.length; i++) {
      final value = object.machines[i];
      bytesCount += ExerciseMachineSchema.estimateSize(
        value,
        offsets,
        allOffsets,
      );
    }
  }
  bytesCount += 3 + object.movementPatterns.length * 3;
  {
    for (var i = 0; i < object.movementPatterns.length; i++) {
      final value = object.movementPatterns[i];
      bytesCount += value.name.length * 3;
    }
  }
  bytesCount += 3 + object.primaryMuscle.length;
  {
    final value = object.secondaryMuscle;
    if (value != null) {
      bytesCount += 3 + value.length;
    }
  }
  bytesCount += 3 + object.title.length * 3;
  bytesCount += 3 + object.variants.length * 3;
  {
    final offsets = allOffsets[ExerciseVariant]!;
    for (var i = 0; i < object.variants.length; i++) {
      final value = object.variants[i];
      bytesCount += ExerciseVariantSchema.estimateSize(
        value,
        offsets,
        allOffsets,
      );
    }
  }
  return bytesCount;
}

void _exerciseSerialize(
  Exercise object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.description);
  writer.writeByteList(
    offsets[1],
    object.equipment.map((e) => e.index).toList(),
  );
  writer.writeObjectList<ExerciseMachine>(
    offsets[2],
    allOffsets,
    ExerciseMachineSchema.serialize,
    object.machines,
  );
  writer.writeStringList(
    offsets[3],
    object.movementPatterns.map((e) => e.name).toList(),
  );
  writer.writeByteList(
    offsets[4],
    object.primaryMuscle.map((e) => e.index).toList(),
  );
  writer.writeByteList(
    offsets[5],
    object.secondaryMuscle?.map((e) => e.index).toList(),
  );
  writer.writeBool(offsets[6], object.timed);
  writer.writeString(offsets[7], object.title);
  writer.writeObjectList<ExerciseVariant>(
    offsets[8],
    allOffsets,
    ExerciseVariantSchema.serialize,
    object.variants,
  );
}

Exercise _exerciseDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = Exercise(
    description: reader.readStringOrNull(offsets[0]),
    equipment:
        reader
            .readByteList(offsets[1])
            ?.map(
              (e) => _ExerciseequipmentValueEnumMap[e] ?? Equipment.dumbbell,
            )
            .toList() ??
        [],
    machines:
        reader.readObjectList<ExerciseMachine>(
          offsets[2],
          ExerciseMachineSchema.deserialize,
          allOffsets,
          ExerciseMachine(),
        ) ??
        const [],
    movementPatterns:
        reader
            .readStringList(offsets[3])
            ?.map(
              (e) =>
                  _ExercisemovementPatternsValueEnumMap[e] ??
                  MovementPattern.chestPress,
            )
            .toList() ??
        const [],
    primaryMuscle:
        reader
            .readByteList(offsets[4])
            ?.map(
              (e) => _ExerciseprimaryMuscleValueEnumMap[e] ?? Muscle.abdominals,
            )
            .toList() ??
        [],
    secondaryMuscle: reader
        .readByteList(offsets[5])
        ?.map(
          (e) => _ExercisesecondaryMuscleValueEnumMap[e] ?? Muscle.abdominals,
        )
        .toList(),
    timed: reader.readBoolOrNull(offsets[6]) ?? false,
    title: reader.readString(offsets[7]),
    variants:
        reader.readObjectList<ExerciseVariant>(
          offsets[8],
          ExerciseVariantSchema.deserialize,
          allOffsets,
          ExerciseVariant(),
        ) ??
        const [],
  );
  object.id = id;
  return object;
}

P _exerciseDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readStringOrNull(offset)) as P;
    case 1:
      return (reader
                  .readByteList(offset)
                  ?.map(
                    (e) =>
                        _ExerciseequipmentValueEnumMap[e] ?? Equipment.dumbbell,
                  )
                  .toList() ??
              [])
          as P;
    case 2:
      return (reader.readObjectList<ExerciseMachine>(
                offset,
                ExerciseMachineSchema.deserialize,
                allOffsets,
                ExerciseMachine(),
              ) ??
              const [])
          as P;
    case 3:
      return (reader
                  .readStringList(offset)
                  ?.map(
                    (e) =>
                        _ExercisemovementPatternsValueEnumMap[e] ??
                        MovementPattern.chestPress,
                  )
                  .toList() ??
              const [])
          as P;
    case 4:
      return (reader
                  .readByteList(offset)
                  ?.map(
                    (e) =>
                        _ExerciseprimaryMuscleValueEnumMap[e] ??
                        Muscle.abdominals,
                  )
                  .toList() ??
              [])
          as P;
    case 5:
      return (reader
              .readByteList(offset)
              ?.map(
                (e) =>
                    _ExercisesecondaryMuscleValueEnumMap[e] ??
                    Muscle.abdominals,
              )
              .toList())
          as P;
    case 6:
      return (reader.readBoolOrNull(offset) ?? false) as P;
    case 7:
      return (reader.readString(offset)) as P;
    case 8:
      return (reader.readObjectList<ExerciseVariant>(
                offset,
                ExerciseVariantSchema.deserialize,
                allOffsets,
                ExerciseVariant(),
              ) ??
              const [])
          as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _ExerciseequipmentEnumValueMap = {
  'dumbbell': 0,
  'barbell': 1,
  'machine': 2,
  'bodyweight': 3,
  'cable': 4,
};
const _ExerciseequipmentValueEnumMap = {
  0: Equipment.dumbbell,
  1: Equipment.barbell,
  2: Equipment.machine,
  3: Equipment.bodyweight,
  4: Equipment.cable,
};
const _ExercisemovementPatternsEnumValueMap = {
  r'chestPress': r'chestPress',
  r'chestFly': r'chestFly',
  r'row': r'row',
  r'verticalPull': r'verticalPull',
  r'straightArmPulldown': r'straightArmPulldown',
  r'shrug': r'shrug',
  r'backExtension': r'backExtension',
  r'squat': r'squat',
  r'hipHinge': r'hipHinge',
  r'kneeFlexion': r'kneeFlexion',
  r'kneeExtension': r'kneeExtension',
  r'straightLegCalfRaise': r'straightLegCalfRaise',
  r'bentLegCalfRaise': r'bentLegCalfRaise',
  r'lunge': r'lunge',
  r'hipThrust': r'hipThrust',
  r'hipAbduction': r'hipAbduction',
  r'hipAdduction': r'hipAdduction',
  r'shoulderPress': r'shoulderPress',
  r'lateralRaise': r'lateralRaise',
  r'rearDeltFly': r'rearDeltFly',
  r'bicepsCurl': r'bicepsCurl',
  r'tricepsExtension': r'tricepsExtension',
  r'coreFlexion': r'coreFlexion',
  r'coreRotation': r'coreRotation',
  r'coreStability': r'coreStability',
};
const _ExercisemovementPatternsValueEnumMap = {
  r'chestPress': MovementPattern.chestPress,
  r'chestFly': MovementPattern.chestFly,
  r'row': MovementPattern.row,
  r'verticalPull': MovementPattern.verticalPull,
  r'straightArmPulldown': MovementPattern.straightArmPulldown,
  r'shrug': MovementPattern.shrug,
  r'backExtension': MovementPattern.backExtension,
  r'squat': MovementPattern.squat,
  r'hipHinge': MovementPattern.hipHinge,
  r'kneeFlexion': MovementPattern.kneeFlexion,
  r'kneeExtension': MovementPattern.kneeExtension,
  r'straightLegCalfRaise': MovementPattern.straightLegCalfRaise,
  r'bentLegCalfRaise': MovementPattern.bentLegCalfRaise,
  r'lunge': MovementPattern.lunge,
  r'hipThrust': MovementPattern.hipThrust,
  r'hipAbduction': MovementPattern.hipAbduction,
  r'hipAdduction': MovementPattern.hipAdduction,
  r'shoulderPress': MovementPattern.shoulderPress,
  r'lateralRaise': MovementPattern.lateralRaise,
  r'rearDeltFly': MovementPattern.rearDeltFly,
  r'bicepsCurl': MovementPattern.bicepsCurl,
  r'tricepsExtension': MovementPattern.tricepsExtension,
  r'coreFlexion': MovementPattern.coreFlexion,
  r'coreRotation': MovementPattern.coreRotation,
  r'coreStability': MovementPattern.coreStability,
};
const _ExerciseprimaryMuscleEnumValueMap = {
  'abdominals': 0,
  'obliques': 1,
  'biceps': 2,
  'triceps': 3,
  'frontDelts': 4,
  'sideDelts': 5,
  'rearDelts': 6,
  'lowerBack': 7,
  'lats': 8,
  'traps': 9,
  'chest': 10,
  'glutes': 11,
  'gastroc': 12,
  'soleus': 13,
  'hamstrings': 14,
  'quadriceps': 15,
  'adductors': 16,
  'forearms': 17,
  'upperChest': 18,
};
const _ExerciseprimaryMuscleValueEnumMap = {
  0: Muscle.abdominals,
  1: Muscle.obliques,
  2: Muscle.biceps,
  3: Muscle.triceps,
  4: Muscle.frontDelts,
  5: Muscle.sideDelts,
  6: Muscle.rearDelts,
  7: Muscle.lowerBack,
  8: Muscle.lats,
  9: Muscle.traps,
  10: Muscle.chest,
  11: Muscle.glutes,
  12: Muscle.gastroc,
  13: Muscle.soleus,
  14: Muscle.hamstrings,
  15: Muscle.quadriceps,
  16: Muscle.adductors,
  17: Muscle.forearms,
  18: Muscle.upperChest,
};
const _ExercisesecondaryMuscleEnumValueMap = {
  'abdominals': 0,
  'obliques': 1,
  'biceps': 2,
  'triceps': 3,
  'frontDelts': 4,
  'sideDelts': 5,
  'rearDelts': 6,
  'lowerBack': 7,
  'lats': 8,
  'traps': 9,
  'chest': 10,
  'glutes': 11,
  'gastroc': 12,
  'soleus': 13,
  'hamstrings': 14,
  'quadriceps': 15,
  'adductors': 16,
  'forearms': 17,
  'upperChest': 18,
};
const _ExercisesecondaryMuscleValueEnumMap = {
  0: Muscle.abdominals,
  1: Muscle.obliques,
  2: Muscle.biceps,
  3: Muscle.triceps,
  4: Muscle.frontDelts,
  5: Muscle.sideDelts,
  6: Muscle.rearDelts,
  7: Muscle.lowerBack,
  8: Muscle.lats,
  9: Muscle.traps,
  10: Muscle.chest,
  11: Muscle.glutes,
  12: Muscle.gastroc,
  13: Muscle.soleus,
  14: Muscle.hamstrings,
  15: Muscle.quadriceps,
  16: Muscle.adductors,
  17: Muscle.forearms,
  18: Muscle.upperChest,
};

Id _exerciseGetId(Exercise object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _exerciseGetLinks(Exercise object) {
  return [];
}

void _exerciseAttach(IsarCollection<dynamic> col, Id id, Exercise object) {
  object.id = id;
}

extension ExerciseQueryWhereSort on QueryBuilder<Exercise, Exercise, QWhere> {
  QueryBuilder<Exercise, Exercise, QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension ExerciseQueryWhere on QueryBuilder<Exercise, Exercise, QWhereClause> {
  QueryBuilder<Exercise, Exercise, QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(lower: id, upper: id));
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterWhereClause> idNotEqualTo(Id id) {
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

  QueryBuilder<Exercise, Exercise, QAfterWhereClause> idGreaterThan(
    Id id, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterWhereClause> idLessThan(
    Id id, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterWhereClause> idBetween(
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

extension ExerciseQueryFilter
    on QueryBuilder<Exercise, Exercise, QFilterCondition> {
  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNull(property: r'description'),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  descriptionIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNotNull(property: r'description'),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'description',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  descriptionGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'description',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'description',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'description',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'description',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'description',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionContains(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'description',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionMatches(
    String pattern, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'description',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> descriptionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'description', value: ''),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  descriptionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'description', value: ''),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentElementEqualTo(Equipment value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'equipment', value: value),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentElementGreaterThan(Equipment value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'equipment',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentElementLessThan(Equipment value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'equipment',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentElementBetween(
    Equipment lower,
    Equipment upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'equipment',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'equipment', length, true, length, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> equipmentIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'equipment', 0, true, 0, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'equipment', 0, false, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentLengthLessThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'equipment', 0, true, length, include);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentLengthGreaterThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'equipment', length, include, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  equipmentLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'equipment',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'id', value: value),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> idGreaterThan(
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

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> idLessThan(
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

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> idBetween(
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

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> machinesLengthEqualTo(
    int length,
  ) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'machines', length, true, length, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> machinesIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'machines', 0, true, 0, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> machinesIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'machines', 0, false, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  machinesLengthLessThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'machines', 0, true, length, include);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  machinesLengthGreaterThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'machines', length, include, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> machinesLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'machines',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementEqualTo(
    MovementPattern value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'movementPatterns',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementGreaterThan(
    MovementPattern value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'movementPatterns',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementLessThan(
    MovementPattern value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'movementPatterns',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementBetween(
    MovementPattern lower,
    MovementPattern upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'movementPatterns',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'movementPatterns',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'movementPatterns',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'movementPatterns',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'movementPatterns',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'movementPatterns', value: ''),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsElementIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'movementPatterns', value: ''),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'movementPatterns', length, true, length, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'movementPatterns', 0, true, 0, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'movementPatterns', 0, false, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsLengthLessThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'movementPatterns', 0, true, length, include);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsLengthGreaterThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'movementPatterns',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  movementPatternsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'movementPatterns',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleElementEqualTo(Muscle value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'primaryMuscle', value: value),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleElementGreaterThan(Muscle value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'primaryMuscle',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleElementLessThan(Muscle value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'primaryMuscle',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleElementBetween(
    Muscle lower,
    Muscle upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'primaryMuscle',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'primaryMuscle', length, true, length, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'primaryMuscle', 0, true, 0, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'primaryMuscle', 0, false, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleLengthLessThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'primaryMuscle', 0, true, length, include);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleLengthGreaterThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'primaryMuscle', length, include, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  primaryMuscleLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'primaryMuscle',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNull(property: r'secondaryMuscle'),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNotNull(property: r'secondaryMuscle'),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleElementEqualTo(Muscle value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'secondaryMuscle', value: value),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleElementGreaterThan(Muscle value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'secondaryMuscle',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleElementLessThan(Muscle value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'secondaryMuscle',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleElementBetween(
    Muscle lower,
    Muscle upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'secondaryMuscle',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'secondaryMuscle', length, true, length, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'secondaryMuscle', 0, true, 0, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'secondaryMuscle', 0, false, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleLengthLessThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'secondaryMuscle', 0, true, length, include);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleLengthGreaterThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'secondaryMuscle',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  secondaryMuscleLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'secondaryMuscle',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> timedEqualTo(
    bool value,
  ) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'timed', value: value),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'title',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'title',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'title',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'title',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'title',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'title',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleContains(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'title',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleMatches(
    String pattern, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'title',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'title', value: ''),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> titleIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'title', value: ''),
      );
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> variantsLengthEqualTo(
    int length,
  ) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'variants', length, true, length, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> variantsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'variants', 0, true, 0, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> variantsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'variants', 0, false, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  variantsLengthLessThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'variants', 0, true, length, include);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition>
  variantsLengthGreaterThan(int length, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(r'variants', length, include, 999999, true);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> variantsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'variants',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }
}

extension ExerciseQueryObject
    on QueryBuilder<Exercise, Exercise, QFilterCondition> {
  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> machinesElement(
    FilterQuery<ExerciseMachine> q,
  ) {
    return QueryBuilder.apply(this, (query) {
      return query.object(q, r'machines');
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterFilterCondition> variantsElement(
    FilterQuery<ExerciseVariant> q,
  ) {
    return QueryBuilder.apply(this, (query) {
      return query.object(q, r'variants');
    });
  }
}

extension ExerciseQueryLinks
    on QueryBuilder<Exercise, Exercise, QFilterCondition> {}

extension ExerciseQuerySortBy on QueryBuilder<Exercise, Exercise, QSortBy> {
  QueryBuilder<Exercise, Exercise, QAfterSortBy> sortByDescription() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'description', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> sortByDescriptionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'description', Sort.desc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> sortByTimed() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'timed', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> sortByTimedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'timed', Sort.desc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> sortByTitle() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'title', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> sortByTitleDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'title', Sort.desc);
    });
  }
}

extension ExerciseQuerySortThenBy
    on QueryBuilder<Exercise, Exercise, QSortThenBy> {
  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByDescription() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'description', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByDescriptionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'description', Sort.desc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByTimed() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'timed', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByTimedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'timed', Sort.desc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByTitle() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'title', Sort.asc);
    });
  }

  QueryBuilder<Exercise, Exercise, QAfterSortBy> thenByTitleDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'title', Sort.desc);
    });
  }
}

extension ExerciseQueryWhereDistinct
    on QueryBuilder<Exercise, Exercise, QDistinct> {
  QueryBuilder<Exercise, Exercise, QDistinct> distinctByDescription({
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'description', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<Exercise, Exercise, QDistinct> distinctByEquipment() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'equipment');
    });
  }

  QueryBuilder<Exercise, Exercise, QDistinct> distinctByMovementPatterns() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'movementPatterns');
    });
  }

  QueryBuilder<Exercise, Exercise, QDistinct> distinctByPrimaryMuscle() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'primaryMuscle');
    });
  }

  QueryBuilder<Exercise, Exercise, QDistinct> distinctBySecondaryMuscle() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'secondaryMuscle');
    });
  }

  QueryBuilder<Exercise, Exercise, QDistinct> distinctByTimed() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'timed');
    });
  }

  QueryBuilder<Exercise, Exercise, QDistinct> distinctByTitle({
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'title', caseSensitive: caseSensitive);
    });
  }
}

extension ExerciseQueryProperty
    on QueryBuilder<Exercise, Exercise, QQueryProperty> {
  QueryBuilder<Exercise, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<Exercise, String?, QQueryOperations> descriptionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'description');
    });
  }

  QueryBuilder<Exercise, List<Equipment>, QQueryOperations>
  equipmentProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'equipment');
    });
  }

  QueryBuilder<Exercise, List<ExerciseMachine>, QQueryOperations>
  machinesProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'machines');
    });
  }

  QueryBuilder<Exercise, List<MovementPattern>, QQueryOperations>
  movementPatternsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'movementPatterns');
    });
  }

  QueryBuilder<Exercise, List<Muscle>, QQueryOperations>
  primaryMuscleProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'primaryMuscle');
    });
  }

  QueryBuilder<Exercise, List<Muscle>?, QQueryOperations>
  secondaryMuscleProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'secondaryMuscle');
    });
  }

  QueryBuilder<Exercise, bool, QQueryOperations> timedProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'timed');
    });
  }

  QueryBuilder<Exercise, String, QQueryOperations> titleProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'title');
    });
  }

  QueryBuilder<Exercise, List<ExerciseVariant>, QQueryOperations>
  variantsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'variants');
    });
  }
}

// **************************************************************************
// IsarEmbeddedGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types, experimental_member_use

const ExerciseVariantSchema = Schema(
  name: r'ExerciseVariant',
  id: -3880671533282608263,
  properties: {
    r'id': PropertySchema(id: 0, name: r'id', type: IsarType.long),
    r'name': PropertySchema(id: 1, name: r'name', type: IsarType.string),
  },

  estimateSize: _exerciseVariantEstimateSize,
  serialize: _exerciseVariantSerialize,
  deserialize: _exerciseVariantDeserialize,
  deserializeProp: _exerciseVariantDeserializeProp,
);

int _exerciseVariantEstimateSize(
  ExerciseVariant object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.name.length * 3;
  return bytesCount;
}

void _exerciseVariantSerialize(
  ExerciseVariant object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeLong(offsets[0], object.id);
  writer.writeString(offsets[1], object.name);
}

ExerciseVariant _exerciseVariantDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = ExerciseVariant(
    id: reader.readLongOrNull(offsets[0]) ?? 0,
    name: reader.readStringOrNull(offsets[1]) ?? '',
  );
  return object;
}

P _exerciseVariantDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readLongOrNull(offset) ?? 0) as P;
    case 1:
      return (reader.readStringOrNull(offset) ?? '') as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

extension ExerciseVariantQueryFilter
    on QueryBuilder<ExerciseVariant, ExerciseVariant, QFilterCondition> {
  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  idEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'id', value: value),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  idGreaterThan(int value, {bool include = false}) {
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

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  idLessThan(int value, {bool include = false}) {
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

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  idBetween(
    int lower,
    int upper, {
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

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'name',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'name',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'name', value: ''),
      );
    });
  }

  QueryBuilder<ExerciseVariant, ExerciseVariant, QAfterFilterCondition>
  nameIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'name', value: ''),
      );
    });
  }
}

extension ExerciseVariantQueryObject
    on QueryBuilder<ExerciseVariant, ExerciseVariant, QFilterCondition> {}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types, experimental_member_use

const ExerciseMachineSchema = Schema(
  name: r'ExerciseMachine',
  id: -6745582524990238588,
  properties: {
    r'earlier': PropertySchema(id: 0, name: r'earlier', type: IsarType.bool),
    r'factor': PropertySchema(id: 1, name: r'factor', type: IsarType.double),
    r'gymId': PropertySchema(id: 2, name: r'gymId', type: IsarType.long),
    r'id': PropertySchema(id: 3, name: r'id', type: IsarType.long),
    r'isBaseline': PropertySchema(
      id: 4,
      name: r'isBaseline',
      type: IsarType.bool,
    ),
    r'loading': PropertySchema(
      id: 5,
      name: r'loading',
      type: IsarType.string,
      enumMap: _ExerciseMachineloadingEnumValueMap,
    ),
    r'name': PropertySchema(id: 6, name: r'name', type: IsarType.string),
    r'samples': PropertySchema(id: 7, name: r'samples', type: IsarType.long),
    r'spread': PropertySchema(id: 8, name: r'spread', type: IsarType.double),
    r'variantId': PropertySchema(
      id: 9,
      name: r'variantId',
      type: IsarType.long,
    ),
  },

  estimateSize: _exerciseMachineEstimateSize,
  serialize: _exerciseMachineSerialize,
  deserialize: _exerciseMachineDeserialize,
  deserializeProp: _exerciseMachineDeserializeProp,
);

int _exerciseMachineEstimateSize(
  ExerciseMachine object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  {
    final value = object.loading;
    if (value != null) {
      bytesCount += 3 + value.name.length * 3;
    }
  }
  bytesCount += 3 + object.name.length * 3;
  return bytesCount;
}

void _exerciseMachineSerialize(
  ExerciseMachine object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeBool(offsets[0], object.earlier);
  writer.writeDouble(offsets[1], object.factor);
  writer.writeLong(offsets[2], object.gymId);
  writer.writeLong(offsets[3], object.id);
  writer.writeBool(offsets[4], object.isBaseline);
  writer.writeString(offsets[5], object.loading?.name);
  writer.writeString(offsets[6], object.name);
  writer.writeLong(offsets[7], object.samples);
  writer.writeDouble(offsets[8], object.spread);
  writer.writeLong(offsets[9], object.variantId);
}

ExerciseMachine _exerciseMachineDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = ExerciseMachine(
    earlier: reader.readBoolOrNull(offsets[0]) ?? false,
    factor: reader.readDoubleOrNull(offsets[1]),
    gymId: reader.readLongOrNull(offsets[2]),
    id: reader.readLongOrNull(offsets[3]) ?? 0,
    isBaseline: reader.readBoolOrNull(offsets[4]) ?? false,
    loading:
        _ExerciseMachineloadingValueEnumMap[reader.readStringOrNull(
          offsets[5],
        )],
    name: reader.readStringOrNull(offsets[6]) ?? '',
    samples: reader.readLongOrNull(offsets[7]) ?? 0,
    spread: reader.readDoubleOrNull(offsets[8]) ?? 0,
    variantId: reader.readLongOrNull(offsets[9]),
  );
  return object;
}

P _exerciseMachineDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readBoolOrNull(offset) ?? false) as P;
    case 1:
      return (reader.readDoubleOrNull(offset)) as P;
    case 2:
      return (reader.readLongOrNull(offset)) as P;
    case 3:
      return (reader.readLongOrNull(offset) ?? 0) as P;
    case 4:
      return (reader.readBoolOrNull(offset) ?? false) as P;
    case 5:
      return (_ExerciseMachineloadingValueEnumMap[reader.readStringOrNull(
            offset,
          )])
          as P;
    case 6:
      return (reader.readStringOrNull(offset) ?? '') as P;
    case 7:
      return (reader.readLongOrNull(offset) ?? 0) as P;
    case 8:
      return (reader.readDoubleOrNull(offset) ?? 0) as P;
    case 9:
      return (reader.readLongOrNull(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _ExerciseMachineloadingEnumValueMap = {
  r'stack': r'stack',
  r'plates': r'plates',
  r'cable': r'cable',
};
const _ExerciseMachineloadingValueEnumMap = {
  r'stack': MachineLoading.stack,
  r'plates': MachineLoading.plates,
  r'cable': MachineLoading.cable,
};

extension ExerciseMachineQueryFilter
    on QueryBuilder<ExerciseMachine, ExerciseMachine, QFilterCondition> {
  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  earlierEqualTo(bool value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'earlier', value: value),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  factorIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNull(property: r'factor'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  factorIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNotNull(property: r'factor'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  factorEqualTo(double? value, {double epsilon = Query.epsilon}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'factor',
          value: value,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  factorGreaterThan(
    double? value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'factor',
          value: value,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  factorLessThan(
    double? value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'factor',
          value: value,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  factorBetween(
    double? lower,
    double? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'factor',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  gymIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNull(property: r'gymId'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  gymIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNotNull(property: r'gymId'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  gymIdEqualTo(int? value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'gymId', value: value),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  gymIdGreaterThan(int? value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'gymId',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  gymIdLessThan(int? value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'gymId',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  gymIdBetween(
    int? lower,
    int? upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'gymId',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  idEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'id', value: value),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  idGreaterThan(int value, {bool include = false}) {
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

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  idLessThan(int value, {bool include = false}) {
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

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  idBetween(
    int lower,
    int upper, {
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

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  isBaselineEqualTo(bool value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'isBaseline', value: value),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNull(property: r'loading'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNotNull(property: r'loading'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingEqualTo(MachineLoading? value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'loading',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingGreaterThan(
    MachineLoading? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'loading',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingLessThan(
    MachineLoading? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'loading',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingBetween(
    MachineLoading? lower,
    MachineLoading? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'loading',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'loading',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'loading',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'loading',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'loading',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'loading', value: ''),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  loadingIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'loading', value: ''),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'name',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'name',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'name',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'name', value: ''),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  nameIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'name', value: ''),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  samplesEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'samples', value: value),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  samplesGreaterThan(int value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'samples',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  samplesLessThan(int value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'samples',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  samplesBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'samples',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  spreadEqualTo(double value, {double epsilon = Query.epsilon}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'spread',
          value: value,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  spreadGreaterThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'spread',
          value: value,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  spreadLessThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'spread',
          value: value,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  spreadBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'spread',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,

          epsilon: epsilon,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  variantIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNull(property: r'variantId'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  variantIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        const FilterCondition.isNotNull(property: r'variantId'),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  variantIdEqualTo(int? value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'variantId', value: value),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  variantIdGreaterThan(int? value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'variantId',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  variantIdLessThan(int? value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'variantId',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<ExerciseMachine, ExerciseMachine, QAfterFilterCondition>
  variantIdBetween(
    int? lower,
    int? upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'variantId',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }
}

extension ExerciseMachineQueryObject
    on QueryBuilder<ExerciseMachine, ExerciseMachine, QFilterCondition> {}
