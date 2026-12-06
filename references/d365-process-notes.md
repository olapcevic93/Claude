# D365 F&O process notes

Facts about standard processes, verified on data. Skills (`xpp-codegen`, `playwright`) read the section for the process at hand and add new facts when they find them. One line per fact; say where it was verified (environment, company).

## General ledger: vouchers from subledger documents

- Every `GeneralJournalAccountEntry` of a subledger document (e.g. vendor invoice), inventory and accrual lines included, is created by the transfer to GL (`SubledgerJournalTransferCommand`), set-based, with one text per voucher (`getTransactionText`). There is no per-line insert to hook; the delegate `insertedGeneralJournalAccountEntry` runs after the insert. (IWG07/USMF)
- `SubledgerJournalAccountEntry` has no text field: text set on `LedgerVoucher` / `LedgerVoucherObject` during posting never reaches the general ledger. (IWG07/USMF)
- Source line of a voucher line: through `GeneralJournalAccountEntrySubledgerJournalAccountEntry` → `SubledgerJournalAccountEntryDistribution` → `AccountingDistribution.SourceDocumentLine` (vendor balance, expense, tax); inventory lines have no distribution and match `InventTransPosting` on voucher, date, ledger dimension and posting type. Reversals of product receipt postings and indirect cost lines match neither. (IWG07/USMF)
- Lines of several source lines on the same account and posting type are summarised into one voucher line.
- Transfer to GL can be asynchronous (`SubledgerJournalTransferRule.TransferMode` = 1): the batch service (`DynamicsAxBatch`) must run.
- Demo data reuses voucher numbers: filter `GeneralJournalEntry` by `SubledgerVoucher`, `SubledgerVoucherDataAreaId` and `AccountingDate`.

## Purchase order to vendor invoice (posting from X++)

- Create with `AxPurchTable` / `AxPurchLine`; set `parmLineNumber` when "System trade line number increment" is 0 (USMF). (IWG07/USMF)
- Confirm (`DocumentStatus::PurchaseOrder`), post the product receipt (`DocumentStatus::PackingSlip`), then invoice with `PurchUpdate::PackingSlip`; with three-way matching an invoice needs a receipt. (IWG07/USMF)
- Use items and inventory dimensions from earlier invoiced lines (`PURCHLINE.PURCHSTATUS = 3`); variant items or warehouses that require a location fail with "Inventory dimension ... must be specified". Items from different item groups post to different accounts. (IWG07/USMF)
- `FormLetter` posting writes errors to the infolog without throwing: check that the journal record exists.
- `VendInvoiceInfoLine` has no `Name` field: use `VendDocumentLineMap::name()`.
- Posting a few invoices takes 5 to 15 minutes on a dev VM.
