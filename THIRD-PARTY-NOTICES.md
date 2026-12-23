# Third-Party Notices

This repository source code **does not vendor any third-party library source code**. All third-party dependencies are declared by `pubspec.yaml` / `pubspec.lock`, fetched via pub from official sources during build time, and authorized under their respective original open-source licenses, independent of this project's [LICENSE](LICENSE) (dual license). When using, distributing, or performing secondary development based on this project, please comply with the respective protocols of the following components together.守下列组件各自的协议。

Packages under the `packages/` directory such as `flutter_ai_kit*` and `flutter_cloud_sync*` series are self-developed components of this project, belonging to the licensed software body and subject to the project LICENSE, **not third-party components**.

> The list below is verified based on the LICENSE text in each package distribution (compiled in July 2026, totaling 51 direct third-party dependencies, **no GPL / LGPL / AGPL items**). Transitive dependencies can be viewed using `flutter pub deps`; if inconsistent with upstream statements, upstream prevails.
>
> **English**: This repository does **not vendor** any third-party source code. All dependencies are declared in `pubspec.yaml` / `pubspec.lock` and fetched by pub at build time under their own licenses, independent of this project's dual [LICENSE](LICENSE_EN). Packages under `packages/` (`flutter_ai_kit*`, `flutter_cloud_sync*`) are first-party components covered by the project LICENSE. The list below was verified against each package's published LICENSE text (as of 2026-07, 51 direct third-party dependencies, **no GPL / LGPL / AGPL**); upstream prevails in case of discrepancy.

## Direct dependencies

**Flutter SDK / flutter_localizations** — BSD-3-Clause

**MIT（20）**
archive · country_flags · csv · dio · drift · excel · file_picker · fl_chart · flutter_image_compress · flutter_list_view · flutter_riverpod · flutter_svg · gbk_codec · in_app_review · permission_handler · reorderable_grid_view · sqlite3_flutter_libs · supabase_flutter · uuid · yaml

**BSD-3-Clause（26）**
collection · connectivity_plus · crypto · flutter_local_notifications · gal · home_widget · http · image_cropper · in_app_purchase · in_app_purchase_storekit · intl · jovial_svg · local_auth · open_filex · package_info_plus · path · path_provider · qr_flutter · quick_actions · record · share_plus · shared_preferences · url_launcher · visibility_detector · webview_flutter · webview_flutter_wkwebview

**Apache-2.0（4）**
app_links · decimal · image_picker · table_calendar

**BSD-2-Clause（1）**
timezone

---

If you find any inconsistency between this list and the actual upstream protocol, feel free to submit an Issue to correct it.
