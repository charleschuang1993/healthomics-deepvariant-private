# Pitfall catalog (error → root cause → fix)

Every error hit building this pipeline. Scan this when something fails — odds are it's here.

## Platform / storage

**HealthOmics not available in the Region (e.g. Tokyo).** → Use a supported Region
(us-east-1, us-west-2, Frankfurt, Ireland, London, Tel Aviv, etc.). Keep the S3 bucket there
too.

**`accessLogLocation` validation failed.** Needs the bucket to allow
`logging.s3.amazonaws.com` to `s3:PutObject`, and no SSE-KMS. → Turn access logging OFF on
first store creation; add later if needed.

**`fallbackLocation` validation failed.** The fallback writer is the HealthOmics service. →
Add a bucket policy allowing `omics.amazonaws.com` to `s3:PutObject`. NOTE: different principal
from accessLog — the two policies are not interchangeable.

## Upload / import

**Browser upload of a 90 GB FASTQ is infeasible** (~79 KB/s). → Use `aws s3 cp` (set
`max_concurrent_requests 20`); ~200× faster and resumable.

**Put FASTQ into the manifest field.** The manifest is a ≤1 MB JSON *describing* file
locations, not the data. → Write a small manifest.json pointing at the S3 FASTQ.

**Import 403:** the `OmicsStorage-...` role lacks read on the bucket. → Add inline policy with
`s3:GetObject` / `GetBucketLocation` / `ListBucket` on the bucket and `bucket/*`. (This *read*
grant is distinct from the fallback *write* grant.)

**Policy JSON syntax error (missing comma).** → Each array element needs a comma except the
last; each bucket needs both `arn:aws:s3:::name` and `arn:aws:s3:::name/*`.

## Running a workflow

**Run S3 access denied via s3alias** when feeding a read set by its `s3://...s3alias/...` URI.
The s3alias path needs two grants (IAM + the sequence store's own access policy). → Use the
native `omics://` URI instead; it needs only `omics:GetReadSet`.

```
omics://ACCOUNT.storage.REGION.amazonaws.com/STORE_ID/readSet/READSET_ID/source1
```

**Ready2Run DeepVariant → 0-byte VCF (the big one).** Run reports success but VCF is 0 bytes;
fq2bam succeeded. Task log shows
`NvInfer ERROR: Serialization (assertion safeVersionRead == safeSerializationVersion failed ...
Serialized Engine Version: 96)`. The image's DeepVariant TensorRT engine doesn't match its
runtime; call_variants fails to deserialize but the wrapper exits 0, so HealthOmics writes a
header-only VCF. This is an image bug — retrying repeats it. → Build a clean Parabricks image
and run a private workflow (see `private-workflow.md`). Add `test -s VCF || exit 1` in the WDL.

## Private workflow build

**`.pem` permissions too open.** → `chmod 600 KEY.pem`.

**NGC `..._amazon_linux` tag not found** (only goes up to early tags). → Use mainline
`nvcr.io/nvidia/clara/clara-parabricks:<tag>`.

**ECR `CreateRepository` / `SetRepositoryPolicy` AccessDenied** under PowerUser. → Do those
one-off admin actions in the console (or attach `...ContainerRegistryFullAccess`). `docker
push` works fine under PowerUser.

**WDL `command <<<` collapsed to `command <`** when authored via heredoc; registration fails
"Unexpected token ... command <". → `sed -i 's/^  command <$/  command <<</' main.wdl` and
verify with `grep -n 'command'`. Check `>>>` too. Better: upload the file.

**start-run input validation: `unknown input/output: X`.** inputs.json passed a key the WDL
doesn't declare. Goes PENDING → STOPPING → FAILED with empty task list. → Remove the stray key
(or add it to the WDL). Extra fields in parameter-template.json are harmless; extra keys in
inputs.json are not. Not billed (never reached RUNNING).

## Reference

**Parabricks needs `.fasta` + `.fasta.fai` co-located**, but HealthOmics localizes each File
into its own dir. → Symlink them together in the task before `pbrun` (the provided WDL does
this). Staging GRCh38 from the Broad public bucket keeps the expected filenames.
