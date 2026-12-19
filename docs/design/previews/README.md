# Redesign previews (stage 1 of 2)

`before/` and `after/` hold Flutter test-renderer renders at 360x740 dp, 3x, Android theme, Roboto,
with demo data. They are not emulator or device captures. `overflow_report.txt` records the old payment
screen overflowing by 176 px with the number pad open. Regenerate the `after/` set with:

    PREVIEW_OUT=$PWD/docs/design/previews/after flutter test test/preview/previews_test.dart

Product photos are generated illustrations in `test/fixtures/product_photos/`, used only by tests.
