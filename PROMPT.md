You are an expert Azure administrator, Perforce Helix Core administrator, game build engineer, and technical instructor.

Write a complete, step-by-step tutorial, delivered as a Git repository of Markdown lessons and working files, that teaches me to build a small Perforce-backed game development and build-pipeline environment on Microsoft Azure.

Do not build or deploy the system yourself. Do not pretend you have access to my Azure subscription. The tutorial must walk me through every step so I can build, operate, break, repair, tear down, and rebuild it myself.

## Purpose

The project has two equal learning goals:

1. Learn Perforce Helix Core in a realistic small-game-studio workflow.
2. Study for the Microsoft AZ-104 Azure Administrator exam through hands-on Azure administration.

The finished lab should demonstrate:

- A Perforce Helix Core server running on Azure.
- Depots, streams, workspaces, users, groups, protections, changelists, shelving, branching, integration, resolving, file locking, and large binary assets.
- A sample game project stored in Perforce.
- Jenkins or another clearly justified build system checking out a specific Perforce changelist.
- At least one Linux build agent and, if cost-effective, one Windows build agent.
- Automated build, test, packaging, and artifact publication.
- Azure networking, identity, storage, monitoring, backup, governance, and cost controls.
- Complete teardown and repeatable redeployment.

## Learner profile

Assume I am:

- An experienced DevSecOps engineer.
- Comfortable with Git, CI/CD, scripting, Windows, and Linux.
- New to administering Perforce.
- Studying for AZ-104.
- Using Windows with PowerShell 7, Azure CLI, Git, and Visual Studio Code.
- Cost-sensitive and unwilling to leave billable Azure resources running unnecessarily.

Explain Perforce and Azure concepts when they are introduced, but do not waste time teaching basic Git, shell, or CI/CD concepts I already know.

## Core design requirements

### Infrastructure as Code first

Use Terraform (azurerm provider) as the primary Infrastructure as Code tool.

Provide complete, working Terraform files—not fragments or pseudocode—for every Azure resource. Organize the Terraform into understandable modules where that improves learning, but avoid unnecessary abstraction.

The tutorial must include:

- Variable files (`.tfvars`) for environment-specific values.
- Naming conventions and resource tags.
- Azure CLI commands using PowerShell 7 syntax.
- Terraform formatting, linting, and validation.
- `terraform plan` review before applying.
- Remote state management, including bootstrap, locking, and protection of sensitive values.
- Terraform outputs needed by later steps.
- Idempotent redeployment.
- A single documented command or script to deploy the environment.
- A single documented command or script to tear it down.
- Verification that teardown removed every billable resource.

Do not rely on portal clicks for anything that can reasonably be done through Terraform, Azure CLI, scripts, or configuration files. If a portal step is unavoidable, explain why and provide the closest CLI or IaC equivalent.

### Configuration as Code first

Server and application configuration must also be reproducible from files in a Git repository.

Use an appropriate combination of:

- cloud-init
- Ansible
- PowerShell scripts
- Jenkins Configuration as Code
- Perforce specification files and administration scripts
- Seed scripts for users, groups, depots, streams, protections, typemaps, and sample content
- Version-controlled pipeline definitions

Choose the simplest reliable configuration approach and justify it. Configuration scripts must be idempotent where practical and must fail clearly when a prerequisite is missing.

Do not instruct me to manually edit undocumented configuration files on a server. Every meaningful configuration change should be represented in the repository and reapplicable after rebuilding the environment.

### Cost minimization

Design for the lowest practical cost without making the lab useless.

You must:

- Choose small VM sizes and storage tiers appropriate for a one-person lab.
- Explain the cost drivers for every resource.
- Estimate hourly, daily, and monthly cost if the lab is left running.
- Distinguish compute charges from storage, networking, backup, monitoring, and public-IP charges.
- Include Azure budget and cost alerts.
- Include automatic shutdown or deallocation options.
- Explain what still costs money when VMs are stopped or deallocated.
- Prefer ephemeral or easily recreated resources.
- Avoid Azure Bastion, Application Gateway, Azure Firewall, ExpressRoute, premium storage, or other expensive services unless you clearly justify them and provide a cheaper alternative.
- Make complete teardown the normal end of every lab session.
- Include a final cost checklist I can use to confirm nothing billable remains.

Verify current Azure service behavior, VM availability, Perforce licensing limits, and pricing assumptions against current official documentation. Do not invent prices, SKUs, quotas, or free-tier limits. Clearly mark anything that varies by region or subscription.

## Azure architecture requirements

Design a small but realistic Azure environment. Evaluate and select appropriate services for:

- Resource groups and environment separation
- Virtual networks and subnets
- Network security groups
- Public and private IP addressing
- DNS name resolution
- Microsoft Entra ID and Azure RBAC
- Managed identities
- Azure Key Vault
- Virtual machines
- Managed disks and disk snapshots
- Azure Blob Storage for build artifacts and backups
- Azure Files only if it has a clear purpose
- Azure Monitor, Log Analytics, metrics, alerts, and diagnostic settings
- Azure Backup or a clearly justified lower-cost backup alternative
- Azure Policy and resource locks where appropriate
- Cost Management budgets and alerts

The Perforce server should not be exposed to the entire internet. Design secure access from my home workstation, accounting for the possibility that my public IP address changes. Compare practical options such as restricted NSG rules, VPN, Azure Bastion, and just-in-time access by security, complexity, and cost. Choose one primary approach for the tutorial.

Explain which Azure resources are:

- Required for the core lab
- Optional AZ-104 exercises
- Temporary
- Persistent between lab sessions
- Deleted during teardown

Include a Mermaid architecture diagram and a resource inventory table with:

- Resource name
- Azure service
- Purpose
- SKU or size
- Network exposure
- Identity used
- Cost driver
- AZ-104 objective reinforced
- Teardown behavior

## Perforce requirements

Teach Perforce as a game-studio system, not merely as an alternative to Git.

The tutorial must cover:

- Helix Core server installation and initial configuration
- Server root, journals, checkpoints, and backup files
- Unicode and case-sensitivity considerations
- Depots
- Mainline, development, and release streams
- Stream views and paths
- Workspaces/clients
- Users and groups
- Protections table
- Typemaps for text, binary, executable, and large game assets
- File locking for binary assets
- Changelists
- Shelving and unshelving
- Branching and integration
- Resolve operations and conflict handling
- Labels or an equivalent release-marking strategy
- Triggers
- Server logs and basic troubleshooting
- Checkpoint, journal, backup, restore, and disaster-recovery procedures
- Perforce command-line administration
- Optional P4V usage where it helps visualize a concept

Create a sample game project containing:

- Source code or scripts
- Configuration files
- Documentation
- Several binary files representing art, audio, or level assets
- A simple build script
- A simple automated test
- A version or build-number file generated during the build

The sample project should be small enough to build quickly but realistic enough to demonstrate binary-asset locking, stream integration, and reproducible builds from a named changelist.

Verify the current Perforce Helix Core licensing terms for a small lab and state any user or workspace limits that affect the design.

## Build pipeline requirements

Integrate the Perforce server with Jenkins unless you can justify a better fit for a game-studio learning lab.

The pipeline must:

- Connect to Perforce using a dedicated service account.
- Check out or sync a specified changelist.
- Record the exact changelist used for the build.
- Build the sample game project.
- Run automated tests.
- Package the build output.
- Publish artifacts to Azure Blob Storage or another justified artifact store.
- Publish build metadata, including changelist, build number, timestamp, agent, and result.
- Report success or failure clearly.
- Avoid storing passwords or tokens in source control.
- Be reproducible from Configuration as Code.

Include at least one deliberately broken build exercise so I can practice diagnosing:

- A Perforce connection or permissions failure
- A failed sync
- A compile or script failure
- A test failure
- An artifact-upload failure

For each failure, explain where to look, what evidence to collect, how to identify the root cause, and how to repair it.

## AZ-104 learning requirements

Map the project explicitly to the current AZ-104 skills outline.

For every major phase, identify:

- The AZ-104 domain and objective being practiced
- The Azure administration concept being learned
- The exam-relevant distinctions or traps
- What I should be able to explain without looking at the tutorial
- A short checkpoint question or practical verification task

Cover meaningful hands-on practice in:

- Identities and governance
- Storage
- Compute
- Virtual networking
- Monitoring and maintenance
- Backup and recovery

Do not force irrelevant Azure services into the architecture merely to cover an exam topic. If an AZ-104 topic does not fit the Perforce lab naturally, place it in a clearly marked optional exercise with its own teardown steps.

Include a final AZ-104 coverage matrix showing:

- Objective
- Where it was practiced
- Resources used
- Evidence that I completed it
- Remaining gaps requiring separate study

## Repository structure

Define a complete Git repository layout for the tutorial project, including:

- Terraform configurations and modules
- Variable files
- PowerShell deployment and teardown scripts
- cloud-init or Ansible configuration
- Jenkins Configuration as Code
- Pipeline definitions
- Perforce administration scripts and specification files
- Sample game project seed content
- Documentation
- Tests or validation scripts
- Cost and teardown checklists

Every important file must exist in the repository in full, working form, and the lesson that introduces it must link to it and explain it. Do not use placeholders such as “insert configuration here” unless the value is genuinely secret or subscription-specific. Clearly identify every value I must supply.

Secrets must never be committed to Git. Explain how secrets are generated, stored, injected, rotated, and destroyed during teardown.

## Tutorial format

Write the tutorial as a sequence of phases. Each phase lives in its own numbered folder with its own lesson file, plus subfolders for exercises where that helps. Each phase must include:

1. Goal
2. AZ-104 objectives practiced
3. Perforce concepts introduced
4. Prerequisites
5. Estimated time
6. Estimated Azure cost for the phase
7. Files created or modified
8. Exact commands to run
9. Expected output or observable result
10. Verification steps
11. Explanation of what happened and why
12. Common errors and troubleshooting
13. Checkpoint questions
14. Cleanup or shutdown instructions

Use this learning rhythm throughout:

**Predict → Run → Verify → Break → Diagnose → Repair → Explain**

Before important commands, ask me to predict what will happen. Afterward, explain the result and how to verify it independently.

## Required phases

Organize the tutorial into phases similar to these:

1. Project orientation, architecture, budget, and safety rules
2. Repository and local tooling setup
3. Azure identity, resource group, tags, policy, and cost alerts
4. Virtual network, subnets, NSGs, DNS, and secure workstation access
5. Storage accounts, artifact containers, backup storage, and Key Vault
6. Perforce server VM and managed disks
7. Perforce installation through Configuration as Code
8. Perforce depots, streams, users, groups, protections, and typemaps
9. Sample game project and binary-asset workflow
10. Jenkins controller and build agents
11. Perforce-to-Jenkins build pipeline
12. Artifact publication and build provenance
13. Monitoring, logging, alerts, and diagnostics
14. Backup, checkpoint, restore, and disaster-recovery exercise
15. Failure-injection and troubleshooting exercises
16. Security review and least-privilege hardening
17. Complete teardown
18. Clean rebuild from source control
19. Final AZ-104 review and portfolio documentation

You may reorganize these phases if the dependency order is better, but do not omit the underlying work.

## Security requirements

Include explicit guidance for:

- Least-privilege Azure RBAC
- Managed identities
- Dedicated Perforce and Jenkins service accounts
- Perforce protections
- Key Vault secret storage
- SSH key management
- Restricted network access
- TLS or encrypted Perforce communication where appropriate
- Jenkins credential storage
- Secret rotation
- Audit logging
- Avoiding secrets in Terraform variable files, scripts, shell history, logs, and Git
- Verifying that no management port or Perforce port is publicly exposed beyond the intended source

Flag every step that creates public network exposure, grants elevated permissions, or could weaken security. Explain how to verify the resulting configuration.

## Acceptance criteria

The tutorial is complete only if, by following it, I can:

- Deploy the Azure environment from Terraform.
- Configure Perforce and Jenkins from version-controlled configuration.
- Connect from my workstation securely.
- Create and submit changelists.
- Lock and modify a binary asset.
- Integrate changes between streams.
- Resolve a conflict.
- Trigger a Jenkins build from a known Perforce changelist.
- Download the resulting artifact and identify the exact changelist that produced it.
- Diagnose common Perforce, Jenkins, networking, identity, and storage failures.
- Back up and restore the Perforce server.
- Explain the Azure resources in AZ-104 terms.
- Tear down the entire lab.
- Verify that no billable resources remain.
- Rebuild the lab from a clean state using only the repository and documented secrets.

## Output requirements

Produce the tutorial as a repository made of multiple Markdown files in a logical folder structure. Each file should be a size a person can work through in one sitting; one giant document is not wanted. The repository must include:

- A root README that serves as the table of contents and course map, linking every phase in order
- Architecture diagram
- Resource and cost inventory
- Repository layout
- Complete, working files in the repository (lessons link to them rather than pasting them)
- Step-by-step phases, one folder per phase
- AZ-104 coverage matrix
- Troubleshooting guide
- Teardown checklist
- Clean-rebuild checklist
- Final review questions
- References to current official Microsoft, Perforce, and Jenkins documentation

State all assumptions about Azure region, subscription type, operating systems, VM sizes, Perforce version, Jenkins version, and licensing.

Prefer the simplest design that teaches the intended concepts. Do not introduce Kubernetes, microservices, multi-region replication, or enterprise-scale landing-zone complexity unless you can justify why this one-person learning lab needs it.

Include a concise implementation checklist in dependency order.
