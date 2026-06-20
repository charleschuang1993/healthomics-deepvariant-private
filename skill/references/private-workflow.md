# Phase 3 (private path): Build container, write WDL, register, run

Use this when Ready2Run is broken (e.g. the silent 0-byte DeepVariant VCF) or when you want a
version-controlled pipeline. The strategy: pull a clean Parabricks image from NGC, push it to
your private ECR, and run DeepVariant as a private WDL workflow against an existing BAM (no
re-alignment).

## Why a private workflow

HealthOmics private workflows require the container to come from your own ECR. So the route is
**NGC → your EC2 → your ECR**. A clean, pinned image avoids the TensorRT engine-version
mismatch that breaks the Ready2Run image.

## Step A: Build & push the Parabricks image to ECR

Do this on a short-lived EC2 instance with Docker (CloudShell is too small — ~1 GB home dir).
The instance role needs ECR push; creating the repo / setting its policy may need extra
permissions (do those in the console if denied).

```bash
# On the EC2 instance
chmod 600 KEY.pem                 # SSH refuses a key that's group/world-readable
# ... ssh in, install docker, then:

# Log in to NGC (literal username '$oauthtoken', password = your NGC API key)
echo "$NGC_API_KEY" | docker login nvcr.io --username '$oauthtoken' --password-stdin

ACCT=ACCOUNT_ID; REGION=YOUR_REGION; TAG=4.5.1-1
SRC=nvcr.io/nvidia/clara/clara-parabricks:${TAG}     # mainline image, NOT the *_amazon_linux line
ECR=${ACCT}.dkr.ecr.${REGION}.amazonaws.com/parabricks:${TAG}

docker pull ${SRC}
docker tag ${SRC} ${ECR}
aws ecr get-login-password --region ${REGION} | docker login --username AWS --password-stdin ${ACCT}.dkr.ecr.${REGION}.amazonaws.com
docker push ${ECR}
```

Then set an ECR **repository policy** so HealthOmics can pull (console: ECR → repo →
Permissions → Edit policy JSON, or CLI if the role allows it):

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

Verify, then terminate the EC2 (the image lives in ECR independently):

```bash
aws ecr list-images --repository-name parabricks --region YOUR_REGION
```

## Step B: The WDL (BAM → VCF)

A single-task workflow. Critical details baked in: symlink index files next to their data
(HealthOmics localizes each File into its own dir, but Parabricks wants them co-located), and
a non-empty-output guard so a silent 0-byte VCF fails the run.

The full, ready-to-use `main.wdl` and `parameter-template.json` are in
`../scripts/main.wdl` and `../scripts/parameter-template.json`.

**Authoring gotcha:** if you build the WDL with a shell heredoc (`cat > main.wdl << 'EOF'`),
the `command <<<` triple-angle can collapse to a single `<` and registration fails with
"Unexpected token ... command <". After writing, verify and fix:

```bash
grep -n 'command' main.wdl                       # must read: command <<<
sed -i 's/^  command <$/  command <<</' main.wdl  # fix if collapsed
```

Prefer uploading the file over pasting, to avoid this entirely.

## Step C: inputs.json

Every key MUST be an input the WDL actually declares — HealthOmics validates inputs strictly.
An extra key (e.g. a leftover `gvcfMode`) makes the run fail at input-check with
`unknown input/output`.

```json
{
  "inputBam":       "s3://YOUR_BUCKET/path/sorted.bam",
  "inputBai":       "s3://YOUR_BUCKET/path/sorted.bam.bai",
  "referenceFasta": "s3://YOUR_BUCKET/ref/Homo_sapiens_assembly38.fasta",
  "referenceFai":   "s3://YOUR_BUCKET/ref/Homo_sapiens_assembly38.fasta.fai",
  "containerUri":   "ACCOUNT_ID.dkr.ecr.YOUR_REGION.amazonaws.com/parabricks:4.5.1-1",
  "outputPrefix":   "sample",
  "numGpus":        4,
  "taskCpus":       48,
  "taskMemGiB":     180
}
```

## Step D: Register and run

```bash
cd workflow && zip definition.zip main.wdl && cd ..

WF_ID=$(aws omics create-workflow \
  --name deepvariant-bam2vcf --engine WDL --main main.wdl \
  --definition-zip fileb://workflow/definition.zip \
  --parameter-template file://workflow/parameter-template.json \
  --accelerators GPU --region YOUR_REGION --query 'id' --output text)

# wait for ACTIVE
until [ "$(aws omics get-workflow --id $WF_ID --region YOUR_REGION --query 'status' --output text)" = "ACTIVE" ]; do sleep 10; done

RUN_ID=$(aws omics start-run \
  --workflow-id $WF_ID --workflow-type PRIVATE \
  --role-arn OMICS_WORKFLOW_ROLE_ARN \
  --output-uri s3://YOUR_BUCKET/deepvariant-output/ \
  --parameters file://inputs.json --name deepvariant-private \
  --storage-capacity 1200 --region YOUR_REGION --query 'id' --output text)
echo "Run ID: $RUN_ID"
```

`--storage-capacity 1200` (GiB) must be large enough to localize the BAM + reference. Monitor
and interpret per `monitoring-commands.md`; the run typically reaches RUNNING, then DeepVariant
streams ProgressMeter across chromosomes and finishes. The VCF lands under
`s3://YOUR_BUCKET/deepvariant-output/RUN_ID/out/`.
