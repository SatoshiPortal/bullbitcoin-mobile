# Transactions

## Dependencies

- `sync` supplies wallet-relative transaction history and wallet revisions; Transactions owns the display projection.
- `exchange` supplies order details and recorded fiat amounts, and `swaps` supplies public order and wallet transaction evidence.
- `bull_ui` pages render the Activity history in both the app and the web atlas; Transactions supplies localized copy, resolved row data, and actions.
