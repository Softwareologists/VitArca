/// The app name people see, and the prefix of the files the app writes for
/// them. A rebrand changes these values; code identifiers use the `phr`
/// codename and never the brand.
abstract final class Brand {
  /// The two halves of the wordmark, drawn in two colours.
  static const nameLead = 'Well';
  static const nameTail = 'Strand';
  static const name = '$nameLead$nameTail';
  static const fileSlug = 'wellstrand';
}
