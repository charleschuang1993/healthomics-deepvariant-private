# Monitoring & verification commands

Query/verify commands for every phase. All `get`/`list` queries are free — query freely.
Replace `RUN_ID`, `TASK_ID`, etc. **Tip:** paste multi-flag commands as a single line; a `\`
line-continuation with a trailing space breaks the command.

## Identity / environment

```bash
aws sts get-caller-identity          # who am I / which account / which role
aws configure get region
```

## Storage & reference

```bash
aws omics get-sequence-store --id STORE_ID --region REGION
aws omics get-read-set-metadata --sequence-store-id STORE_ID --id READSET_ID --region REGION
aws omics get-reference-metadata --reference-store-id REFSTORE_ID --id REF_ID --region REGION
aws s3 ls s3://YOUR_BUCKET/ref/ --human-readable        # confirm FASTA (~3GB) + .fai (~160KB)
```

## IAM / permissions (debug access-denied)

```bash
aws iam list-attached-role-policies --role-name ROLE_NAME
aws iam list-role-policies --role-name ROLE_NAME
aws iam get-role-policy --role-name ROLE_NAME --policy-name POLICY_NAME
aws iam get-role --role-name ROLE_NAME --query 'Role.AssumeRolePolicyDocument'   # trust
aws s3api get-bucket-policy --bucket YOUR_BUCKET --query 'Policy' --output text
```

## ECR / image

```bash
aws ecr list-images --repository-name parabricks --region REGION
aws ecr describe-images --repository-name parabricks --region REGION
aws ecr get-repository-policy --repository-name parabricks --region REGION --query 'policyText' --output text
```

## Workflow & run status

```bash
aws omics get-workflow --id WF_ID --region REGION --query 'status' --output text
aws omics get-workflow --id WF_ID --region REGION --query 'statusMessage' --output text   # if FAILED
aws omics get-run --id RUN_ID --region REGION --query 'status' --output text
aws omics get-run --id RUN_ID --region REGION --query '{status:status,statusMessage:statusMessage,failureReason:failureReason}' --output json
```

Run status → billing: PENDING / STARTING / STOPPING are **not** billed; only RUNNING is.
COMPLETED = success; FAILED bills up to the failure point.

## Task status & logs

```bash
aws omics list-run-tasks --id RUN_ID --region REGION --query 'items[].{name:name,status:status,gpus:gpus,instanceType:instanceType}' --output table
aws omics list-run-tasks --id RUN_ID --region REGION --query 'items[].taskId' --output text
```

- Empty `[]` early in RUNNING is normal (tasks not yet registered while large inputs localize).
- `instanceType` shows the actual instance (e.g. `omics.g5.12xlarge` = 4× A10G).

Engine log (workflow-engine level) and task log (Parabricks progress):

```bash
aws logs get-log-events --log-group-name /aws/omics/WorkflowLog --log-stream-name run/RUN_ID/engine --region REGION --query 'events[-15:].[message]' --output text
aws logs get-log-events --log-group-name /aws/omics/WorkflowLog --log-stream-name run/RUN_ID/task/TASK_ID --region REGION --query 'events[-25:].[message]' --output text
```

In the task log, `ProgressMeter` advancing across chromosomes = DeepVariant working normally.
The failure signal to watch for: `safeVersionRead == safeSerializationVersion failed`
(TensorRT engine/runtime mismatch — the Ready2Run bug).

## Output VCF

```bash
aws s3 ls s3://YOUR_BUCKET/deepvariant-output/RUN_ID/out/ --recursive --human-readable
```

Confirm the VCF is hundreds of MB, not 0 bytes.
