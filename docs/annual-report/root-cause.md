# Annual Report Preview & Clipping Root Cause

Branch: `fix/annual-report-pages-preview`
Evidence file: `lib/pages/report/annual_report_page.dart` (lines 536–665)

## Root Causes Found
1. **Single ultra-tall image fitted with `BoxFit.contain`:**
   - `_renderPosterToImage()` rendered all 7 report sections into one continuous vertical PNG (capped at `4096 px` height in `v1.0.6+`, previously even taller at `pixelRatio: 2.0`).
   - `_AnnualReportPosterPreview` displayed it using `Image.memory(_imageBytes, fit: BoxFit.contain)`. Fitting a ~1:8 vertical image into a phone viewport shrinks it to ~25% of screen width with huge black bars on both sides.
2. **Off-screen unconstrained layout clipped the right edge:**
   - The poster was mounted inside `Positioned(left: -10000, child: Material(child: poster))` with no tight page width / page-split boundary, clipping right-side labels, values, and bars inside `BeeAnnualPosterPreview`.
3. **No paged PDF output or zoomable page viewer:**
   - The preview could neither swipe page-by-page nor zoom cleanly at full screen width.

## Fix
- Replace the single-strip PNG capture with a multi-page **A4 Portrait PDF** (`lib/services/report/annual_report_pdf_generator.dart`) using bundled OFL `NotoSans-Regular.ttf` / `NotoSans-Bold.ttf` (`₹` supported, searchable text, explicit page margins, wrapping text, strict `Hide Income` stripping, Wave Tracker header/footer with `Page X of Y`).
- Display it in a full-screen safe-area route (`lib/pages/report/annual_report_pdf_preview_page.dart`) backed by `PdfPreview` (full-width pages, pinch/pan zoom, page navigation, Share PDF, Print, and a live `Hide Income` toggle that regenerates cleanly).
