# Why-What-How explanation

Use when Ognjen asks to explain a requirement, FDD, PRD/FRS, ticket or design "high level: why, what, how".

## Rules

1. **Why = the root driver only.** One or two lines: the law, regulation, business obligation or defect that forces the change. Leave out consequences, risks, history, stakeholder agreements, timelines and benefits.
2. **What = the change to the system, in one or two lines.** Say what D365 F&O (or the target system) must do differently. Don't list business rules, scope tables, use cases, holds, evidence or reporting features.
3. **How = the technical mechanism, in a few lines.** Name the objects or components that change (ER format, class, table, integration, batch) and the data flow: where the value comes from and where it goes. Mention only what drives the build.
4. **Leave out** open questions, risks, milestones, stakeholders, metrics, source registers and approval details, unless asked.
5. **Flag a simplification that would break the build.** If a mechanism can't be covered by the obvious approach (for example, it needs an external API call that an ER format cannot make), state it in one line under How. Don't drop it.
6. **Length:** the whole answer should fit on one screen. Numbered points, one line each, sub-points only where needed.
7. **Vocabulary:** use the system's own terms (vendor payment journal, ER format, settled invoice), not the document's business vocabulary.

## Example (BS-18475, KSeF in Polish vendor payments)

1. **Why?**
   1. From 1 Jan 2027, Polish law (Art. 108g VAT Act) requires a bank transfer paying a KSeF e-invoice to quote that invoice's KSeF number.
2. **What?**
   1. D365 F&O must populate the KSeF reference in the payment title of Polish vendor payments that settle KSeF invoices.
3. **How?**
   1. The KSeF number is already stored on the vendor invoice (Basware mapping, DFO-24572).
   2. Change the vendor payment ER format so it reads the KSeF number from the settled invoice and puts it first in the payment title (max 140 characters).
   3. Flag: when one transfer pays 2 or more KSeF invoices, the law requires a KSeF *collective identifier*. D365 has to request it from the KSeF API and store it before the file is generated, which an ER edit alone cannot do.
