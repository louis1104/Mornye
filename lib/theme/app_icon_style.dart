import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/theme_settings.dart';

/// The icon style of the Material theme, carried by the theme so every icon
/// reads it and a change of style rebuilds them.
class AppIconStyleTheme extends ThemeExtension<AppIconStyleTheme> {
  const AppIconStyleTheme(this.style);

  final AppIconStyle style;

  @override
  AppIconStyleTheme copyWith({AppIconStyle? style}) =>
      AppIconStyleTheme(style ?? this.style);

  @override
  AppIconStyleTheme lerp(covariant AppIconStyleTheme? other, double t) =>
      other == null || t < 0.5 ? this : other;

  // Equal themes must compare equal, or every rebuild of the app would
  // animate a theme that has not changed.
  @override
  bool operator ==(Object other) =>
      other is AppIconStyleTheme && other.style == style;

  @override
  int get hashCode => style.hashCode;
}

extension AppIconStyleThemeData on ThemeData {
  /// This theme with its icons drawn in [style].
  ThemeData withIconStyle(AppIconStyle style) => copyWith(
    extensions: [
      for (final extension in extensions.values)
        if (extension is! AppIconStyleTheme) extension,
      AppIconStyleTheme(style),
    ],
  );
}

extension AppIconStyleContext on BuildContext {
  /// How the Material theme draws icons here: rounded unless the theme says
  /// otherwise.
  AppIconStyle get iconStyle =>
      Theme.of(this).extension<AppIconStyleTheme>()?.style ??
      AppIconStyle.rounded;
}
