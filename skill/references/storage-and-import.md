# Phase 1: Storage & Import (FASTQ → read set)

Goal: get paired-end FASTQ into HealthOmics so a workflow can read it. Replace `ALL_CAPS`
placeholders with the user's values.

## 1. Create a sequence store

Console → HealthOmics → Sequence stores → Create. Key settings:

- **Region must be one where HealthOmics exists** (e.g. us-east-1). Not Tokyo.
- **fallbackLocation** is required by the console: set `s3://YOUR_BUCKET/fallback/`. The bucket
  needs a policy allowing `omics.amazonaws.com` to `s3:PutObject` (see pitfalls).
- **accessLogging**: turn OFF on first creation (it needs a *different* principal,
  `logging.s3.amazonaws.com`; add later if wanted).

## 2. Upload FASTQ to S3 with the CLI

Never use the browser for multi-GB files.

```bash
aws configure set default.s3.max_concurrent_requests 20
aws s3 cp "R1.fastq.gz" s3://YOUR_BUCKET/ --region YOUR_REGION
aws s3 cp "R2.fastq.gz" s3://YOUR_BUCKET/ --region YOUR_REGION
```

Verify sizes match the local files:

```bash
aws s3 ls s3://YOUR_BUCKET/ --region YOUR_REGION --human-readable
```

(Windows note: cross-drive `cd /d D:\path`; list files with `dir`, not `ls`.)

## 3. Write a manifest.json (NOT the data itself)

The manifest is a small (≤1 MB) JSON that *describes* where the FASTQ lives — it is not where
you put the 50 GB file.

```json
[
  {
    "sourceFiles": {
      "source1": "s3://YOUR_BUCKET/R1.fastq.gz",
      "source2": "s3://YOUR_BUCKET/R2.fastq.gz"
    },
    "sourceFileType": "FASTQ",
    "subjectId": "SUBJECT",
    "sampleId": "SAMPLE",
    "name": "READSET_NAME",
    "description": "Paired-end WGS FASTQ"
  }
]
```

## 4. Import the read set

Console → your sequence store → Import → upload manifest.json → Import. The import role
(an `OmicsStorage-...` role) needs `s3:GetObject` / `GetBucketLocation` / `ListBucket` on the
bucket (this is a *read* permission, distinct from the fallback *write*). See pitfalls if you
hit a 403.

## 5. Confirm the read set is ACTIVE

```bash
aws omics get-read-set-metadata --sequence-store-id STORE_ID --id READSET_ID --region YOUR_REGION
```

Coverage sanity: basesCount / 3.2e9 ≈ fold coverage (e.g. 184.86 Gb → ~57×).

## Reference genome

A GRCh38 reference is needed only at variant-calling time (not for FASTQ import). Two ways:

- **Reference store** (omics:// objects), or
- **S3 FASTA + .fai** — for a private workflow this is simplest. GRCh38 is openly available:

```bash
aws s3 cp s3://broad-references/hg38/v0/Homo_sapiens_assembly38.fasta \
  s3://YOUR_BUCKET/ref/Homo_sapiens_assembly38.fasta
aws s3 cp s3://broad-references/hg38/v0/Homo_sapiens_assembly38.fasta.fai \
  s3://YOUR_BUCKET/ref/Homo_sapiens_assembly38.fasta.fai
```

This keeps the filenames Parabricks expects (`.fasta` + `.fasta.fai`, co-located).
