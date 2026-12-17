/// How an exercise is swapped during a workout, when its machine is taken
/// or the gym does not have it. Each style offers the same exercises in the
/// same order and saves the same things.
enum SwapStyle {
  /// Two items in the exercise's menu, then a page to choose from. A
  /// missing exercise waits in the workout until it is replaced.
  menu,

  /// A swap button on the exercise and one sheet with both reasons. The day
  /// opens with a missing exercise already replaced.
  sheet,

  /// A card on the exercise for what is about this gym, and the choice in
  /// the workout's list, in the row itself.
  list,
}
