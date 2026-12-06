# Phase 18 · AZ-104 review and portfolio

[Course map](../../README.md#course-map) · Previous: [Phase 17](../p17-clean-rebuild/LESSON.md) · Next: none: you've finished the course

**You already know** how to build, run, break, secure, tear down and rebuild the lab. **After this phase** you know exactly which AZ-104 objectives you've practised, can prove each one with evidence from your own `PROGRESS.md`, know which ones the lab doesn't cover and how you'll study them, and have a short portfolio write-up of the project.

## 1. Goal

Turn eighteen phases of practice into exam readiness: a ticked coverage matrix, a study plan for the gaps, answers to the final review questions, and a portfolio summary.

## 2. AZ-104 objectives practiced

All of them that the lab covers, as review. The [coverage matrix](../../reference/az104-coverage.md) lists every objective in the skills outline with where it's practised, the resources, the evidence to collect, and what's left.

**Exam traps to remember** (the ones that came up most in this course)

- **Owner doesn't include data access.** Blob data and Key Vault secrets need data-plane roles (Storage Blob Data *, Key Vault Secrets *) even for the subscription's Owner.
- **NSGs**: lowest priority number wins; NIC and subnet NSGs both apply; the defaults (`AllowVnetInBound`, `DenyAllInBound`) are there even when you don't see them in your code.
- **Stopped is not deallocated.** A VM shut down from inside keeps billing for compute.
- **Soft delete is per service and per kind**: blobs, containers, Key Vaults, Recovery Services vaults and Log Analytics workspaces each have their own retention and rules.
- **Locks beat roles.** Even Owner can't delete a locked resource without removing the lock first.
- **Policy effects differ in timing**: Deny stops a request; Modify changes it as it's made (and needs a managed identity to remediate existing resources); compliance results take time to appear.

## 3. Perforce concepts introduced

None new. The [review questions](../../reference/review-questions.md) include Perforce and Jenkins questions too, because the portfolio should show both.

## 4. Prerequisites

- Phases 0–17, and your `PROGRESS.md` with evidence in it.
- Nothing deployed: this phase needs no Azure resources.

## 5. Estimated time

Two to three hours, plus the time you choose to spend on the gaps.

## 6. Estimated Azure cost for this phase

**$0.** Practising a gap in your own subscription costs whatever that exercise costs: check the prices first, and give every experiment its own resource group so it's one delete to remove.

## 7. Files

- [`reference/az104-coverage.md`](../../reference/az104-coverage.md): the matrix
- [`reference/review-questions.md`](../../reference/review-questions.md): the final review questions
- [`PROGRESS.md`](../../PROGRESS.md): your evidence
- [The AZ-104 study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/az-104): the official skills outline

## 8. Commands

### 8.1 Check the skills outline hasn't changed

Open the study guide and compare its "skills measured as of" date with the one at the top of the coverage matrix. If Microsoft has published a new outline, note the added and removed objectives in `PROGRESS.md` before you go on: the matrix describes the outline it was written against.

### 8.2 Tick the matrix

For each **Core** and **Optional** row in the coverage matrix:

1. Can you explain the objective without opening the lesson? Try out loud, in two minutes.
2. Is there evidence in your `PROGRESS.md` (a command and its output, a screenshot path, a changelist, a build number)?

Only when both are true, copy the row to the **AZ-104 evidence** table in `PROGRESS.md` and tick it. Be strict: an objective you've seen but can't explain isn't done.

🔮 **Predict** before you start: what percentage of the Core rows will you tick on the first pass?

### 8.3 Plan the gaps

List every **Gap** and **Partial** row. For each, write in `PROGRESS.md`:

- the Microsoft Learn module or exercise you'll use (the study guide links them);
- whether you need hands-on practice or reading is enough;
- if hands-on: the resource group name you'll use, and how you'll delete it.

The largest gaps are in compute (ARM templates and Bicep, containers, App Service), and there are smaller ones in identity (licences, external users, SSPR, management groups) and networking (load balancers, user-defined routes, private endpoints).

### 8.4 Answer the review questions

Work through [the review questions](../../reference/review-questions.md) without the lessons. Mark each one you couldn't answer, re-read its phase, and try again a day later.

### 8.5 Write the portfolio summary

One page, in your own words, in `PROGRESS.md` or wherever you keep your portfolio. Suggested headings:

- **What I built**: the architecture in three sentences, and the diagram from [architecture.md](../../reference/architecture.md).
- **Decisions and trade-offs**: three decisions you'd defend in an interview (for example: no public port for Jenkins; P4 checkpoints instead of Azure Backup; teardown every session) and what each cost.
- **What I broke and fixed**: two faults from phase 14, with the evidence that found them.
- **Security**: the findings from phase 15 you'd fix first in production, and why.
- **Numbers**: your total cost from Cost Management, the rebuild time from phase 17, the recovery point and time from phase 13.

> ⚠️ **SECURITY.** Before you share the summary or your copy of the repository: no subscription or tenant IDs, no public IP, no email address, no secret values, no screenshots that show any of them. Search for them: `git grep -nE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'` should find only the lab's documented placeholders and test data.

## 9. Expected output

- 8.1: the date matches, or a short list of changes.
- 8.2: most Core rows ticked. Those you can't tick yet point to a phase to repeat.
- 8.3: a plan for every Gap row.
- 8.4: every question answered, with the hard ones marked for a second pass.
- 8.5: one page you'd show an interviewer.

## 10. Verification

`PROGRESS.md` has every phase row finished, the AZ-104 evidence table filled, a plan for each gap, and the portfolio summary. `./scripts/Test-NoBillableResources.ps1` still prints `Clean`, if you've finished with Azure.

## 11. Explanation

### What the lab practises well, and what it can't

The lab is built around one real workload, so it goes deep where that workload lives: identity and RBAC for machines, storage access and lifecycle, network security for a handful of VMs, monitoring, backup and governance. A Perforce build pipeline has no reason to use App Service, containers, load balancers or ARM templates, and forcing them in would teach the tools without a reason to use them. The matrix says so honestly instead of claiming coverage it doesn't have.

### Evidence over familiarity

Reading a lesson makes a topic feel familiar; familiarity isn't the same as being able to do it. That's why every row needs evidence you produced, and why 8.2 asks you to explain each objective without the lesson. The exam tests the second kind of knowledge.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| A row you practised has no evidence | The evidence was in Azure, which is now torn down | Describe it from memory and your notes; next time, save evidence as you go |
| The study guide's objectives don't match the matrix | Microsoft updated the outline | 8.1; study the new objectives from the guide's links |
| The `git grep` finds a real ID | It was pasted into a note or a file | Remove it, and if it was ever pushed, treat it as published (rewrite history only if it matters, and rotate anything secret) |

## 13. Checkpoint questions

1. Which three objectives would you be least confident about in the exam, and what's your plan for each?
2. Explain, without notes, the difference between a role at subscription scope and one at Key Vault scope, using an identity from the lab.
3. Which objective did you learn most from by breaking something (phase 14) rather than building it?
4. An interviewer asks: "why not just use Azure Backup for the P4 server?" Answer in three sentences.
5. What would you change in the lab's design if it had to support ten developers instead of one?

Answers: [`answers/p18-az104-review/ANSWERS.md`](../../answers/p18-az104-review/ANSWERS.md).

## 14. Cleanup

Nothing deployed. If you rebuilt the lab in phase 17 and kept it: `./scripts/Remove-Lab.ps1 -Mode Full`, then `./scripts/Test-NoBillableResources.ps1`. If you did the optional Azure Backup exercise, check that `rg-p4lab-backup-lab` is gone.
