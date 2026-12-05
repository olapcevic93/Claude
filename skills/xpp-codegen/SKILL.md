---
name: "xpp-codegen"
description: "Turns a D365 F&O FDD/TDD (Google Drive/Docs link, Confluence or Jira link, uploaded file, or pasted text) into generated X++ objects in the target model, then reports what was done as Why? What? How?, where How lists every object created or changed as 'Object: X. Does: Y.' Traces the standard flow in the Microsoft standard code base and searches online for existing solutions. Trigger on 'xpp-codegen', 'generate the code for this FDD', or /xpp-codegen with an FDD/TDD."
---

# X++ code generation (D365 F&O)

Generate the X++ objects an FDD/TDD needs, then report what was done.

## Where the code is

| What | Where |
|---|---|
| Microsoft standard code | `~\.claude\references\models\PackagesLocalDirectory`; if that folder does not exist, `K:\AosService\PackagesLocalDirectory`. |
| Custom models on this dev machine | `K:\AosService\PackagesLocalDirectory`, listed by `aot.py models`. |
| Custom models from other projects (archives) | `~\.claude\references\models\` |

Every object is one XML file: `<Package>\<Model>\<AxType>\<Name>.xml`, e.g. `ApplicationSuite\Foundation\AxClass\SubledgerJournalTransferCommand.xml`.

## Lookup script

`python -I ~/.claude/skills/xpp-codegen/scripts/aot.py <command>`.

| Command | Returns |
|---|---|
| `models` | Custom models on this machine: package, model, layer, display name. |
| `find <Name> [AxType]` | File path of every object with that name. |
| `methods <Name>` | Every method and delegate of the object, with its access modifier (public, protected, private). |
| `lines <Name> <text>` | The lines of the object's file that contain `<text>`, with their line numbers. |
| `label <text>` | Label IDs whose English text contains `<text>`, e.g. `label "Invoice and delivery"` returns `@SYS316644`. |

## Project script

`python -I ~/.claude/skills/xpp-codegen/scripts/vsproj.py [--repo <GitRepoPath>] <ProjectName> <Package> <AxType\ObjectName> ...` creates the `.sln` and `.rnrproj` for the target model, with the objects grouped in folders by type (Classes, Table Extensions, Form Extensions, Label Files, ...).

Where it goes depends on the dev VM's source control:

| Source control | How it is recognised | Solution | Project |
|---|---|---|---|
| Git | A folder in `~\source\repos` that has a `.git` folder and D365 or FO in its name (e.g. `IWG-D365FO-Core`). | `<GitRepo>\Projects\<ProjectName>.sln` | `<GitRepo>\Projects\<ProjectName>\<ProjectName>.rnrproj` |
| TFVC | No such Git repo. | `~\source\repos\<ProjectName>\<ProjectName>.sln` | `~\source\repos\<ProjectName>\<ProjectName>.rnrproj` |

The script detects this itself. If several Git repos match, it lists them; ask which one and pass it with `--repo`.

## Workflow

1. **Read the source.**
   1. Google Drive/Docs link: Drive connector `read_file_content` with the file ID from the URL.
   2. Confluence/Jira: Atlassian tools. Uploaded file: docx/pdf skill. Pasted text: use as-is.
2. **Why / What.** Invoke the `why-what-how` skill.
3. **Classify the change.**
   1. New from scratch: no custom model is read.
   2. Extension of Microsoft standard: read the standard code only.
   3. Change to something already custom: read that object in its custom model.
   4. Read any other custom model only when the request says so.
4. **Target model.** Take it from the request. If not given, use `D365_MODEL` from the file in `~\.claude\references\d365-environments\` whose `VM_HOSTNAME` matches `hostname`. If that is empty too, run `models` and ask which one.
5. **Invoke the `best-practices` skill.** Every object generated follows it.
6. **Find the standard objects.**
   1. Process logic: locate the class and method where standard produces the value or record (`find`, `methods`, `lines`).
   2. Screens: if the FDD names a screen, tab or field caption, run `label` on that text, then `lines <Form> <LabelId>` to find the form and control. The display menu item usually has the form's name.
   3. If metadata gives no answer, search online for the screen's navigation path.
7. **Search online** (WebSearch, standard mode) for a standard feature or known solution to the gap; use it if one exists.
8. **Generate the code.**
   1. Write each object as an XML file in the target model folder.
   2. Copy the XML structure from a standard object of the same type (`find`).
   3. New labels go in the target model's existing en-US label file.
   4. Add to the target model's descriptor `ModuleReferences` the package of every table, class and EDT the code uses (`find` shows the package as the first folder after the root).
9. **Create the solution and project** with `vsproj.py`, containing every object created or changed. Name it per `best-practices`; the task number comes from the request.
10. **Report** in the format below.

## Output format

```
**Source:** <document title + link>
**Solution:** `<path to .sln>`

**Why?**
<1-2 lines: the gap or driver.>

**What?**
<1-2 lines: what F&O now does differently.>

**How?**
Standard flow: <1-2 lines: where standard creates the record/value; class.method; hook used.>

1. Object: `<ObjectName>` (<type>, New/Extended) - `<file path>`. Does: <1-2 sentences.>
2. Object: ...

```

## Style

- One line per object; "Does" says what the change achieves, not how it is coded.
- Use system terms (voucher, subledger journal, GeneralJournalAccountEntry.Text), not FDD business vocabulary.

## Example (Mainstem Line Description FDD)

**Why?**
Vouchers created from posted vendor invoices do not carry the invoice line descriptions.

**What?**
For vendors with "Post line description" on, each voucher line shows the description of the invoice line it came from.

**How?**
Standard flow: the transfer to GL (`SubledgerJournalTransferCommand`) creates `GeneralJournalAccountEntry` with one header text from `getTransactionText`. The writing methods are private, so the change subscribes to the delegate `insertedGeneralJournalAccountEntry`.

1. Object: `VendTable.{Model}` (table extension, Extended). Does: adds `{Prefix}IsLineDescriptionPosted` so the behaviour is switched on per vendor.
2. Object: `VendTable.{Model}` (form extension, Extended). Does: shows the checkbox on the Invoice and delivery tab.
3. Object: `{Prefix}SubledgerJournalTransferCommandEventHandler` (class, New). Does: for vendor invoices with the flag on, replaces `GeneralJournalAccountEntry.Text` with the source invoice line's `VendInvoiceTrans.Name`.
4. Object: `{LabelFile}` label file (Extended). Does: label and help text for the new field.
