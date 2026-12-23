# Transaction Recording Flow Contract

`TransactionEditorPage` is responsible for page entry points of adding, editing, copying, and transferring; amount calculation and save state remain in the App, while recording layouts are composed by the business UI package. Existing page backups and round-by-round execution records are stored in locally ignored `.docs`.

- Uses compact income/expense/transfer tabs at the top. Amount, two lines of meta info, numeric keypad, and save area are fixed; categories occupy the remaining height exclusively and scroll. 8 logical px are reserved between meta info and the keyboard.
- First line of meta info supports in-place note editing with attachments on the top right; second line contains accounts, dates, and compact tags. Short screens support collapsible notes that expand in place upon tapping.
- Subcategories default to four grids per row; measured by actual text, overflow items take two grids while maintaining original order. Only the category area scrolls; accounts and notes cannot be scrolled away with categories. Custom images fill the icon area and retain failure fallbacks.
- Numeric calculation inherits original Decimal and left-to-right arithmetic rules; independent equals, backspace, long-press to clear, and settlement upon save maintain original semantics.
- Currencies, accounts, historical notes, tags, attachments, and dates all connect to original services. Foreign currencies retain original currency, conversion preview, historical exchange rate snapshots, manual exchange rates, and missing exchange rate blocking.
- New entries allow ledger switching: if there is a draft, confirm first, cancel keeps it, confirmation clears and uses the new ledger's currency. Edit/copy maintains the original ledger; re-verify ledger context and category identity before saving.
- Blank income/expense switches preserve respective default accounts; selections are preserved when drafts exist or "no account set" is explicitly specified.
- Single-screen input for transfer account pairs and amounts. New entries only allow same-currency accounts, while other base currency ledgers can select the same foreign currency account pair; historical cross-currency edits inherit snapshots, and copying as a new entry remains subject to same-currency restrictions.
- Save duplicate prevention. Subsequent tag/attachment failures preserve created transaction IDs, retrying updates original identities; completing "Record Another" clears amount and category.
- Viewport density is determined by full safe height, opening the input method does not switch density. The numeric keypad is retracted when covered by the system keyboard, keeping save actions reachable.

Page compositions and app adaptations are organized under `lib/pages/transaction/recording`, foundational controls reside in the UI package, and recording, amount conversion, categories, forms, and keypads reside in the business UI package. Storage, shared identity, exchange rates, and sync continue to belong to the App; componentization is not achieved by moving the entire state machine into the business package.

See [V4 Product Behavior Conventions](../decisions/v4-product-behavior.md) for long-term product decisions. Geometry, real in-memory database read/write, failure retries, historical snapshots, cancellation, and navigation are verified separately; native screenshots cannot replace data field verification.
