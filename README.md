# GPU-Accelerated DeepVariant on AWS HealthOmics (Private Workflow)

A reproducible private workflow that runs **NVIDIA Parabricks DeepVariant** on AWS
HealthOmics to call germline variants from whole-genome sequencing (WGS) data.

It takes an existing coordinate-sorted, indexed **BAM** and produces a **VCF**, using a
self-managed Parabricks container image in your own ECR. This avoids re-running alignment
and gives you full control over the container version.

> **Why this exists.** The prebuilt *Ready2Run* "Parabricks Germline DeepVariant" pipeline
> can fail silently on some image versions: alignment (`fq2bam`) succeeds and produces a
> valid BAM, but the variant-calling stage exits with a TensorRT engine-version mismatch
> while the wrapper still reports success — leaving you with a **0-byte VCF**. This repo
> builds a clean Parabricks image yourself and runs DeepVariant as a private workflow, with
> an explicit non-empty-output guard so a silent failure can never pass as success.
> See [docs/troubleshooting.md](docs/troubleshooting.md) for the full diagnosis.

---

## What you get

- A WDL private workflow (`workflow/main.wdl`) that runs Parabricks DeepVariant on GPU.
- Helper scripts to build & push the Parabricks image to ECR, and to register + launch the run.
- A documented set of the real-world errors hit while building this, and how each was fixed.
- **A [Claude Skill](skill/) (`skill/wgs-healthomics-deepvariant.skill`)** that packages the
  whole pipeline so Claude can guide you (or your teammates) through it automatically. Upload
  it once and any future "I want to analyze a WGS sample" / "why is my VCF empty?" triggers
  the right phase with all the pitfalls pre-loaded.

## Architecture

```
FASTQ ──(alignment, done elsewhere)──> BAM ──┐
                                             │   this repo
  GRCh38 reference (.fasta + .fai) ──────────┤   ┌─────────────────────────────┐
                                             ├──>│ HealthOmics private workflow │──> VCF
  Parabricks image (your ECR) ───────────────┘   │  Parabricks DeepVariant (GPU)│
                                                 └─────────────────────────────┘
```

The image is pulled once from NVIDIA NGC, pushed to your private ECR, and referenced by the
workflow. HealthOmics pulls it from ECR at run time (granted via an ECR repository policy).

## Prerequisites

- An AWS account with HealthOmics available in your Region (e.g. `us-east-1`).
  HealthOmics is **not** available in every Region — check first.
- An [NVIDIA NGC](https://ngc.nvidia.com/) account + API key (to pull Parabricks).
- A coordinate-sorted, indexed BAM in S3 (`.bam` + `.bam.bai`).
- A GRCh38 reference FASTA + index in S3 (`.fasta` + `.fasta.fai`).
- Docker on a machine that can reach both NGC and your ECR
  (a short-lived EC2 instance works well; see `scripts/01_build_and_push_image.sh`).

## Quick start

All commands use placeholders in `ALL_CAPS` — replace them with your own values.
A single source of truth lives in `examples/config.env.example`; copy it to `config.env`
and fill it in, then `source config.env` before running the scripts.

### 1. Build & push the Parabricks image to ECR

```bash
# On an EC2 instance with Docker and an instance role that can push to ECR
source config.env
bash scripts/01_build_and_push_image.sh
```

Then set the ECR **repository policy** so HealthOmics can pull the image
(console: ECR → your repo → Permissions → Edit policy JSON, or use the CLI in
`scripts/02_set_ecr_policy.sh` if your role has `ecr:SetRepositoryPolicy`):

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "OmicsPull",
    "Effect": "Allow",
    "Principal": { "Service": "omics.amazonaws.com" },
    "Action": [ "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer" ]
  }]
}
```

### 2. Stage the reference (if not already in S3)

GRCh38 is openly available from the Broad public bucket:

```bash
aws s3 cp s3://broad-references/hg38/v0/Homo_sapiens_assembly38.fasta \
  s3://YOUR_BUCKET/ref/Homo_sapiens_assembly38.fasta
aws s3 cp s3://broad-references/hg38/v0/Homo_sapiens_assembly38.fasta.fai \
  s3://YOUR_BUCKET/ref/Homo_sapiens_assembly38.fasta.fai
```

### 3. Register the workflow and start a run

```bash
source config.env
bash scripts/03_register_and_run.sh
```

Monitor:

```bash
aws omics get-run --id RUN_ID --region "$AWS_REGION" --query 'status' --output text
```

When it reaches `COMPLETED`, the VCF is under
`s3://YOUR_BUCKET/OUTPUT_PREFIX/RUN_ID/out/`.

## Repository layout

```
.
├── README.md
├── workflow/
│   ├── main.wdl                 # the DeepVariant BAM->VCF workflow
│   └── parameter-template.json  # HealthOmics parameter schema
├── scripts/
│   ├── 01_build_and_push_image.sh
│   ├── 02_set_ecr_policy.sh
│   └── 03_register_and_run.sh
├── examples/
│   ├── config.env.example       # all placeholders in one place
│   └── inputs.json.example       # run parameters
├── docs/
│   └── troubleshooting.md       # every error hit + root cause + fix
└── skill/                       # Claude Skill version of the whole pipeline
    ├── README.md                # how to install in Claude.ai / Claude Code
    ├── SKILL.md
    ├── references/              # phase-by-phase reference files
    ├── scripts/                 # WDL + parameter template
    └── wgs-healthomics-deepvariant.skill   # packaged, ready to upload
```

## Design notes

- **Reuses an existing BAM** — alignment is the expensive step; if you already have a
  sorted, indexed BAM there's no reason to redo it.
- **Co-locates index files** — HealthOmics localizes each `File` input into its own
  directory, but Parabricks expects `ref.fasta` + `ref.fasta.fai` (and `input.bam` +
  `input.bam.bai`) side by side. The task symlinks them together before calling `pbrun`.
- **Fails loudly on empty output** — `test -s VCF || exit 1` guarantees a silent 0-byte VCF
  can never be reported as a successful run.
- **Pinned container version** — the workflow takes the ECR image URI as a parameter, so the
  Parabricks/TensorRT versions are fully under your control.

## Notes on privacy & cost

- Genomic data is highly sensitive. This repo intentionally contains **no** real account IDs,
  bucket names, or sample identifiers — only placeholders. Keep it that way in your fork.
- HealthOmics private workflows bill only while a run is in the `RUNNING` state; failed runs
  that never reach `RUNNING` (e.g. input-validation failures) are not billed. Sequence/
  reference stores bill per gigabase-month with a 30-day minimum.

## License

MIT — see [LICENSE](LICENSE).

## Acknowledgements

Built with NVIDIA Parabricks and AWS HealthOmics. DeepVariant is developed by Google.
