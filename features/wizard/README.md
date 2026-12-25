# Startup Wizard

Crash reporting opt-ins can be applied only on the launch that collects them. Restored opt-ins are not replayed against the Preferences database. A pending refusal vetoes reporting and remains staged if its SQLite write fails. The wizard journal and Settings writes are not ordered across stores: such a refusal can still override a newer Settings opt-in at the next launch.

## Dependencies

- `bull_exchange` renders the Exchange option. `exchange` supplies the availability policy and applies the pending initial access choice.
- `settings` supplies the translation warning, and `novlang` supplies the store-specific vocabulary.
