/// Kilograms lifted: weight times reps, added up. Not a `double`, so it can
/// not be shown as a weight by mistake: only `formatVolume` words it.
extension type const Volume(double kilograms) {
  static const zero = Volume(0);
}
