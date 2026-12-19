# Dhisme POS redesign previews

`before_after_sheet.png` compares the original screens with the updated dashboard, POS, payment and receipt.
The after renders use a demo discount within the seller's allowed range, so the totals differ.

The previews use Flutter's test renderer at 360 × 740 dp with demo data, Roboto and a mock keyboard.
`before/overflow_report.txt` records the original 176 px payment screen overflow.
`after/08_startup.png` shows the branded Flutter screen during startup. The Android launch screen is rendered by the OS.

Regenerate the `after/` set with:

    PREVIEW_OUT=$PWD/docs/design/previews/after flutter test test/preview/previews_test.dart

Product photos are generated illustrations in `test/fixtures/product_photos/`, used only by tests.

For the Android check, open the app from the launcher and review the transition to login or the signed-in home.
Use a test backend to complete mixed payments and check reopened receipts. After a simulated timeout once the sale
has been recorded, retry and verify one sale, the recorded payment split and one stock deduction.
