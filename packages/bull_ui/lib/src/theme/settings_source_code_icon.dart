import 'package:bull_ui/app_theme.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

class SettingsSourceCodeIcon extends StatelessWidget {
  final Color? color;

  const SettingsSourceCodeIcon({super.key, this.color});

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/github.svg',
    package: 'bull_ui',
    width: 24,
    height: 24,
    colorFilter: ColorFilter.mode(
      color ?? context.appColors.onSurface,
      BlendMode.srcIn,
    ),
  );
}
