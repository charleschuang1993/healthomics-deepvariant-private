---
name: wgs-healthomics-deepvariant
description: >
  End-to-end guide for running whole-genome sequencing (WGS) secondary analysis on AWS
  HealthOmics: FASTQ to VCF via alignment and DeepVariant variant calling. Use this skill
  whenever the user wants to analyze WGS/genome sequencing data on AWS, run DeepVariant or
  Parabricks, set up a HealthOmics sequence store / read set / private workflow, troubleshoot
  a Ready2Run failure (especially a 0-byte VCF), build and push a bioinformatics container to
  ECR for HealthOmics, or interpret a resulting VCF (variant counts, Ti/Tv quality, sex
  determination). Trigger this even when the user only mentions a piece of the pipeline
  ("import my FASTQ", "my DeepVariant run failed", "how do I check my VCF quality") — the
  whole workflow and its known pitfalls live here.
---

# WGS Secondary Analysis on AWS HealthOmics (FASTQ → VCF)

This skill captures a complete, battle-tested workflow for germline WGS secondary analysis on
AWS HealthOmics, plus every pitfall hit along the way and how to get past it. The goal: take
paired-end FASTQ, produce a high-quality VCF, and verify it.

## When to use this skill

Use it for any part of the WGS-on-HealthOmics pipeline: choosing the platform, creating
storage, importing read sets, running variant calling (Ready2Run or a private workflow),
building a Parabricks container, debugging failures, or interpreting the output VCF. The user
does not need to ask for the whole pipeline — a single step ("why is my VCF empty?", "import
my genome") is enough to trigger it.

## The big picture

Secondary analysis is two conceptual steps: **alignment** (FASTQ → BAM) and **variant
calling** (BAM → VCF). On HealthOmics this maps to:

1. **Storage** — create a sequence store, upload FASTQ to S3, import as a read set
2. **Reference** — a GRCh38 reference (reference store or S3 FASTA + .fai)
3. **Variant calling** — Ready2Run (prebuilt, fixed price) or a private workflow (custom, pay
   per compute)
4. **Verify** — confirm the VCF is non-empty and quality is sane (Ti/Tv ≈ 2.0)

## Critical decision: Ready2Run vs private workflow

- **Ready2Run** is fastest to start (a few clicks, fixed price) but is a black box. If its
  container image has a bug, you cannot fix it — you can only switch workflows or go private.
- **Private workflow** takes more setup (build a container, write WDL) but gives full control
  over the container version. This is the reliable path when a Ready2Run image is broken.

**Known failure that forces the private path:** the Ready2Run Parabricks DeepVariant image has
been observed to produce a **silent 0-byte VCF** — alignment succeeds, but variant calling
fails on a TensorRT engine-version mismatch while the wrapper still exits 0, so the run looks
"successful." If you see a 0-byte VCF from Ready2Run DeepVariant, do not retry the same
workflow — it will repeat. Go to the private-workflow path. Full diagnosis and the working
fix are in `references/private-workflow.md`.

## How to proceed

Figure out where the user is and jump in. The detailed, copy-pasteable commands for each phase
live in reference files — read the relevant one before guiding the user through that phase:

- **Storage & import** (sequence store, FASTQ upload, read set) → read
  `references/storage-and-import.md`
- **Private workflow** (build Parabricks image → ECR, write WDL, register, run) → read
  `references/private-workflow.md`
- **Monitoring & querying** (run status, task status, logs, IAM/ECR/S3 verification) → read
  `references/monitoring-commands.md`
- **VCF interpretation** (variant counts, SNP/indel, Ti/Tv quality, sex determination) → read
  `references/vcf-interpretation.md`
- **The full pitfall catalog** (every error + root cause + fix) → read
  `references/pitfalls.md`

Always read the matching reference file before issuing commands for that phase — the pitfalls
are specific and easy to re-hit.

## Hard-won principles (apply throughout)

1. **HealthOmics is not in every Region.** Confirm service availability first; pick one Region
   (e.g. us-east-1) and keep everything there, including the S3 bucket.
2. **Upload large files with the CLI, never the browser.** A 90 GB FASTQ over a browser is
   infeasible; `aws s3 cp` is ~200× faster and resumable.
3. **Feed read sets to workflows via `omics://`, not the s3alias URI.** The s3alias path needs
   two separate grants and tends to fail with access-denied.
4. **`fallbackLocation` and `accessLogLocation` use different service principals**
   (`omics.amazonaws.com` vs `logging.s3.amazonaws.com`) — their policies are not
   interchangeable.
5. **"Reports success" ≠ "succeeded."** Always verify output file sizes. A 0-byte VCF is a
   dangerous silent failure. In private WDL, add `test -s VCF || exit 1` so an empty output
   fails the run loudly.
6. **Pin the container version in a private workflow.** Version mismatches (e.g. TensorRT
   engine vs runtime) are the kind of bug you can only fix when you control the image.
7. **Verify VCF quality, don't just count rows.** Ti/Tv ≈ 2.0 is the gold-standard sanity
   check; far from 2.0 means false positives or a pipeline problem.

## Privacy & cost notes

- Genomic data is highly sensitive. Never put account IDs, bucket names, or sample IDs into
  shared artifacts (repos, forum posts, skills) — use placeholders.
- HealthOmics private workflows bill only while a run is in `RUNNING`; failures that never
  reach `RUNNING` (input-validation errors, etc.) are not billed. Sequence/reference stores
  bill per gigabase-month with a 30-day minimum.
