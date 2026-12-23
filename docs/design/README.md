# Design Resources

Complete pages, interactive HTML, component specifications, and milestone charts have been migrated to the independent public repository [BeeCount-Design](https://github.com/TNT-Likely/BeeCount-Design). The design version corresponding to the App is pinned in [design.lock.json](../../tool/design/design.lock.json).

App standard builds and regressions only depend on this repository's `tool/design/contracts`, test fixtures, and icon vendors. For design maintenance and cross-repository verification, see [Design Contract Documentation](../../tool/design/README.md); for component responsibilities, see [Presentation Layer Architecture](../architecture/presentation-packages.md).

Local preview still uses `http://127.0.0.1:8374/`, with the static root being the adjacent design repository's `card-refresh`, keeping existing `/prototype/demo.html`, `/components/ui-components.html`, and `/boards/...` addresses.

Temporary progress, reviews, execution plans, and QA raw materials are stored in ignored `.docs`; long-term architecture and confirmed behaviors are retained in `docs/architecture` and `docs/decisions`. Design trees in the App's historical commits remain traceable and history is not rewritten.
