# Investigation: Bug in ReceivedInvoiceScreen

## Bug Summary
The PDF generation in `ReceivedInvoiceScreen` fails to correctly display Arabic text and is missing the "Status" column that is present in the UI.

## Root Cause Analysis
1. **Arabic Font Support**: The `pdf` package does not support Arabic characters by default. It requires a custom TrueType font (.ttf) that supports Arabic glyphs.
2. **Text Direction**: Arabic is a Right-to-Left (RTL) language, but the PDF generation code does not specify `textDirection: pw.TextDirection.rtl`.
3. **Missing Column**: The PDF table only includes 5 columns (Name, Code, Weight, Quantity, Date), while the UI `DataTable` includes 6 columns (adding "Status").
4. **Performance/Rebuild issue**: `_confirmInventory` calls `notifyListeners()` for every item in a loop, which can cause multiple unnecessary rebuilds.

## Affected Components
- `lib/screens/received_invoice_screen.dart`
- `lib/providers/inventory_provider.dart` (for the `confirmInventory` notification)

## Implementation Notes
- Added `confirmAllInventory()` to `InventoryProvider` to batch updates and notify only once.
- Updated `ReceivedInvoiceScreen` to use `confirmAllInventory()`.
- Added `textDirection: pw.TextDirection.rtl` to PDF `Page`.
- Added "Status" (الحالة) column to PDF table to match UI.
- *Note on Arabic Font*: While RTL and columns are fixed, correct Arabic glyph rendering still requires a custom .ttf font in assets. I've added a comment in the code to note this.
