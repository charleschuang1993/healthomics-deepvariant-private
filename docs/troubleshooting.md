# Troubleshooting log

Every error hit while building this pipeline, with root cause and fix. These are the kind of
sharp edges you only learn by doing — kept here so the next person doesn't lose a day to them.

---

## 1. The motivating bug: Ready2Run DeepVariant produced a 0-byte VCF

**Symptom.** The prebuilt Ready2Run "Parabricks Germline DeepVariant" run reported
**success**, but the output VCF was **0 bytes**. The BAM (87.6 GB) and BAI were both valid —
alignment had clearly worked.

**Diagnosis (from the task's CloudWatch log).**

```
NvInfer ERROR: 1: Serialization (assertion safeVersionRead == safeSerializationVersion failed.
Version tag does not match. Current Version: 0, Serialized Engine Version: 96), exiting.
...
EXIT_CODE=0
```

Parabricks DeepVariant runs CNN inference through a **TensorRT engine file**. The engine
baked into that image was serialized with a TensorRT version that did not match the runtime,
so it failed to deserialize at the `call_variants` stage. The wrapper still exited `0`, so the
service treated the run as successful and wrote a header-only, 0-byte VCF.

**Why it's nasty.** It's a *silent* failure: you get a "successful" run and an empty file.
If you don't check output sizes, you can ship nothing and not notice.

**Fix / workaround.** Build a clean Parabricks image yourself (a known-good tag), push it to
your own ECR, and run DeepVariant as a private workflow against the existing BAM — which is
exactly what this repo does. The WDL also adds `test -s VCF || exit 1` so an empty VCF fails
the run instead of masquerading as success.

> Before reporting this upstream, confirm it still reproduces on the current Ready2Run image
> version and isn't specific to one Region/run. Ruling out your own variables first is part of
> a credible bug report.

---

## 2. WDL `command <<<` collapsed to `command <`

**Symptom.** `create-workflow` fails registration:

```
(main.wdl Ln 42 Col 11) Unexpected token ... command <
Expected one of: "<<<"  LBRACE
```

**Cause.** Authoring `main.wdl` by pasting into a shell heredoc (`cat > main.wdl << 'EOF'`)
can collapse the triple `<<<` into a single `<`.

**Fix.**

```bash
sed -i 's/^  command <$/  command <<</' main.wdl
grep -n 'command' main.wdl   # confirm it reads: command <<<
```

Also confirm the closing `>>>` survived. Better: upload the file instead of pasting, or use a
`command { ... }` block.

---

## 3. start-run failed: `unknown input/output: gvcfMode`

**Symptom.** Run goes `PENDING -> STOPPING -> FAILED` with no tasks created
(`list-run-tasks` returns `[]`). Engine log:

```
"error": "InputError",
"message": "check JSON input; unknown input/output: gvcfMode"
```

**Cause.** `inputs.json` passed a parameter (`gvcfMode`) that the WDL no longer declared.
HealthOmics validates inputs strictly: **every key in inputs.json must be a declared workflow
input.**

**Fix.** Remove the stray key from `inputs.json` (or re-add it to the WDL). Extra optional
fields in `parameter-template.json` are harmless; extra keys in `inputs.json` are not.

> Not billed: runs that fail before reaching `RUNNING` (pending/starting/stopping) incur no
> compute charges.

---

## 4. ECR: `CreateRepository` / `SetRepositoryPolicy` AccessDenied

**Symptom.**

```
AccessDeniedException ... not authorized to perform: ecr:CreateRepository
(and likewise ecr:SetRepositoryPolicy)
```

**Cause.** The instance role was `AmazonEC2ContainerRegistryPowerUser`, which can push images
but cannot create repos or set repo policies.

**Fix.** Do those two one-off admin actions in the console (ECR → Create repository; ECR →
repo → Permissions → Edit policy JSON), or attach `AmazonEC2ContainerRegistryFullAccess` to
the role. `docker push` itself works fine under PowerUser.

---

## 5. SSH key: "permissions are too open"

**Symptom.** `Permissions 0644 for 'key.pem' are too open.`

**Fix.** `chmod 600 key.pem` — a private key must be readable only by its owner.

---

## 6. NGC image tag not found (`..._amazon_linux`)

**Symptom.** `denied: Access Denied` pulling
`nvcr.io/nvidia/clara/nvidia_clara_parabricks_amazon_linux:<recent tag>`.

**Cause.** That Amazon-Linux-specific image line is old and only goes up to early tags; the
requested recent tag simply doesn't exist there (it's not a permissions problem).

**Fix.** Use the maintained mainline image `nvcr.io/nvidia/clara/clara-parabricks:<tag>`.

---

## 7. Feeding a sequence-store read set: S3 access denied via s3alias

**Symptom.** `S3 access denied` when a workflow input pointed at a read set's
`s3://...s3alias/...` URI.

**Cause.** The s3alias path goes through an S3 access point that needs **two** grants (the IAM
role *and* the sequence store's own access policy).

**Fix.** Use the native `omics://` URI for read sets instead — it goes through the omics API
and needs only a single `omics:GetReadSet` grant.

---

## 8. Reference: prefer co-locating `.fasta` + `.fai`

**Symptom (latent).** Parabricks expects `ref.fasta` and `ref.fasta.fai` side by side, but
HealthOmics localizes each `File` input into its own directory.

**Fix.** The task symlinks both into the working directory with matching names before calling
`pbrun` (see `workflow/main.wdl`). Staging GRCh38 from the Broad public bucket keeps the
expected filenames (`Homo_sapiens_assembly38.fasta` + `.fasta.fai`).
