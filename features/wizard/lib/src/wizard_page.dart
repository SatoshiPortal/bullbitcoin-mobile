/// The pages of the install/upgrade wizard, in render order: the brand
/// welcome (`w-welcome`), then the single settings page (`w-setup`).
enum WizardPage {
  welcome,
  setup;

  bool get isFirst => index == 0;
  bool get isLast => index == values.length - 1;
}
