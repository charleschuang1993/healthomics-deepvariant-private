#!/usr/bin/env bash
# Register the private workflow and start a run.
# Run from the repo root (so workflow/ is reachable). CloudShell is fine for this step.

set -euo pipefail
: "${AWS_REGION:?set AWS_REGION}"
: "${OMICS_ROLE_ARN:?set OMICS_ROLE_ARN (HealthOmics workflow execution role)}"
: "${OUTPUT_URI:?set OUTPUT_URI e.g. s3://YOUR_BUCKET/deepvariant-output/}"
: "${INPUTS_JSON:?set INPUTS_JSON path e.g. examples/inputs.json}"
: "${STORAGE_GIB:=1200}"
: "${RUN_NAME:=deepvariant-private}"

WF_DIR="workflow"

echo ">> Packaging WDL"
( cd "${WF_DIR}" && rm -f definition.zip && zip definition.zip main.wdl >/dev/null )

echo ">> Registering workflow"
WF_ID=$(aws omics create-workflow \
  --name "${RUN_NAME}-wf" \
  --engine WDL \
  --main main.wdl \
  --definition-zip "fileb://${WF_DIR}/definition.zip" \
  --parameter-template "file://${WF_DIR}/parameter-template.json" \
  --accelerators GPU \
  --region "${AWS_REGION}" \
  --query 'id' --output text)
echo "   Workflow ID: ${WF_ID}"

echo ">> Waiting for workflow to become ACTIVE"
until [ "$(aws omics get-workflow --id "${WF_ID}" --region "${AWS_REGION}" --query 'status' --output text)" = "ACTIVE" ]; do
  sleep 10
done
echo "   ACTIVE"

echo ">> Starting run"
RUN_ID=$(aws omics start-run \
  --workflow-id "${WF_ID}" \
  --workflow-type PRIVATE \
  --role-arn "${OMICS_ROLE_ARN}" \
  --output-uri "${OUTPUT_URI}" \
  --parameters "file://${INPUTS_JSON}" \
  --name "${RUN_NAME}" \
  --storage-capacity "${STORAGE_GIB}" \
  --region "${AWS_REGION}" \
  --query 'id' --output text)
echo "   Run ID: ${RUN_ID}"

echo ">> Monitor with:"
echo "   aws omics get-run --id ${RUN_ID} --region ${AWS_REGION} --query 'status' --output text"
