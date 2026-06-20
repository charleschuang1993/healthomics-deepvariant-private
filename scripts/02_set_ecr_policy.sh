#!/usr/bin/env bash
# Grant AWS HealthOmics permission to pull the Parabricks image from your ECR repo.
#
# This is a resource-based policy on the ECR repository itself (like an S3 bucket policy).
# If your current role lacks ecr:SetRepositoryPolicy, do this in the console instead:
#   ECR -> your repo -> Permissions -> Edit policy JSON -> paste the OmicsPull statement.

set -euo pipefail
: "${AWS_REGION:?set AWS_REGION}"
: "${ECR_REPO:?set ECR_REPO}"

POLICY_FILE="$(mktemp)"
cat > "${POLICY_FILE}" <<'JSON'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "OmicsPull",
    "Effect": "Allow",
    "Principal": { "Service": "omics.amazonaws.com" },
    "Action": [ "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer" ]
  }]
}
JSON

aws ecr set-repository-policy \
  --repository-name "${ECR_REPO}" \
  --policy-text "file://${POLICY_FILE}" \
  --region "${AWS_REGION}"

echo ">> Repository policy set. HealthOmics (omics.amazonaws.com) can now pull from ${ECR_REPO}."
rm -f "${POLICY_FILE}"
