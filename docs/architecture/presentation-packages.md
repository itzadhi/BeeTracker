# Presentation Layer and Component Responsibilities

Page and application adaptation code are organized by business domain under `lib/pages`; pure presentation is split into `beecount_ui` and `beecount_business_ui`. Component acceptance entries are located in `lib/dev/component_gallery`. No additional `lib/widgets` or `lib/presentation/v4` compatibility bucket directories will be added.

## Dependency Direction

`pages → beecount_business_ui → beecount_ui → Flutter`. The App's Repository, Riverpod, Drift, HTTP, file, and platform services must not be inversely depended upon by presentation packages.

| Location | Responsibility |
| --- | --- |
| `packages/beecount_ui` | General themes, layouts, buttons, inputs, compact tabs, multi-select, popups, feedback, animations. Accepts controlled values and callbacks only |
| `packages/beecount_business_ui` | Business semantic layouts for accounts, categories, transaction rows, recording, statistics, cloud tasks, authentication, and sharing; receives display models, formatted amounts, ImageProvider, and callbacks |
| `lib/pages/<domain>/<feature>/bindings` | Original resource queries, identity & permissions, default values, localization, exchange rates, formatting, platform operations, atomic writes, and sync |
| `lib/pages/<domain>/<feature>/controllers` | Page state and lifecycle across events; save retries, duplicate prevention, asynchronous request expiration checks |
| `lib/pages/<domain>/<feature>/widgets` | Private compositions, App assets, and theme adaptations for the current page. Not used as cross-domain public component entries |
| `lib/pages/shared` | Truly cross-domain application adaptations, such as ledger selection, page skins, and brand assets. Still does not undertake a second set of data access |
| `lib/dev/component_gallery` | Explicit preview of debug component directories, synthetic scenarios, and real data bindings; release builds must not reference these entries |
| `lib/widget` | Existing desktop and platform modules, maintained separately by actual consumers, not deleted due to similar directory names |

## Business Package Grouping

Internal `src` is grouped by `shared`, `recording`, `transactions`, `resources`, `insights`, `automation`, `assistant`, `cloud_data`, `sharing`, `app_profile`. The resources domain continues to subdivide into accounts, categories, tags, ledgers, etc. Public exports remain stable; the App uses the package's public API and does not directly import `src`.

Pure layouts extract components first, and then the App injects real behavior. For example, two-factor authentication popups collect input, show errors and busy states via the business package, while actual validation is still requested by the App; annual posters are drawn by the business package, while date denominators, currencies, and image exports still belong to the App; recommendation cards do not open URLs or initiate payments inside presentation packages.

`AgentMarkdownText` belongs to the App's Markdown content adaptation; the existing `flutter_agent_ui` SDK explicitly expects the host to provide content, and Markdown dependencies are not added to the SDK merely to empty directories. Skin rendering continues to use the App's original registry, Painter, and bottom tab builder, without copying a skin protocol into the UI package.

## Component and Design Maintenance

Design sources, HTML interaction drafts, and milestone charts are at [BeeCount-Design](https://github.com/TNT-Likely/BeeCount-Design). The App retains only `tool/design/contracts`, version locks, test fixtures, and its own icon generation vendor.

`tool/v4/component_coverage.json`, `component_catalog_coverage.json`, and `foundation_inventory.json` respectively maintain mappings for samples, HTML cards, and foundation widgets. When adding or splitting components, synchronize the real Flutter directory structure, representative states, design sources, and contracts; filling indexes without reachable samples is prohibited.

```sh
python3 tool/v4/verify_component_coverage.py
python3 tool/v4/test_verify_component_coverage.py
flutter test --no-pub test/widgets/v4_component_gallery_test.dart
```

Component coverage, widget tests, and full-page native acceptance provide separate evidence and cannot replace each other. See [UI Quality and Acceptance](../contributing/ui-quality.md) for full-page completion criteria.
