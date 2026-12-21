import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui_catalogue/catalogue_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the catalogue palettes keep the maquette on-error colour', () {
    expect(CatalogueColors.light.onError, AppColors.light.onError);
    expect(CatalogueColors.dark.onError, AppColors.dark.onError);
  });
}
