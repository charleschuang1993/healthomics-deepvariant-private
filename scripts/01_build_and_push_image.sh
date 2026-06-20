#!/usr/bin/env bash
# Build & push the NVIDIA Parabricks image into your private ECR.
#
# Run this on a machine with Docker that can reach both NGC and ECR.
# A short-lived EC2 instance with an instance role granting ECR push is ideal
# (CloudShell is NOT suitable: ~1 GB home dir is too small for a multi-GB image).
#
# Required IAM on the EC2 instance role (or your user): ability to push to ECR.
# Creating the repository and setting its policy may need extra permissions
# (ecr:CreateRepository / ecr:SetRepositoryPolicy) — if your role lacks them,
# create the repo + set the policy in the console instead (see 02_set_ecr_policy.sh).

set -euo pipefail
: "${AWS_ACCOUNT_ID:?set AWS_ACCOUNT_ID}"
: "${AWS_REGION:?set AWS_REGION}"
: "${PARABRICKS_TAG:?set PARABRICKS_TAG e.g. 4.5.1-1}"
: "${ECR_REPO:?set ECR_REPO e.g. parabricks}"
: "${NGC_API_KEY:?set NGC_API_KEY (do NOT hard-code; export it in your shell)}"

SRC_IMG="nvcr.io/nvidia/clara/clara-parabricks:${PARABRICKS_TAG}"
ECR_URI="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${ECR_REPO}:${PARABRICKS_TAG}"

echo ">> Logging in to NGC"
# NGC login uses the literal username '$oauthtoken' and your API key as the password.
echo "${NGC_API_KEY}" | docker login nvcr.io --username '$oauthtoken' --password-stdin

echo ">> Pulling ${SRC_IMG}"
docker pull "${SRC_IMG}"

echo ">> Ensuring ECR repository exists"
aws ecr describe-repositories --repository-names "${ECR_REPO}" --region "${AWS_REGION}" >/dev/null 2>&1 \
  || aws ecr create-repository --repository-name "${ECR_REPO}" --region "${AWS_REGION}" \
  || echo "   (could not create repo via CLI — create it in the console, then re-run)"

echo ">> Logging in to ECR"
aws ecr get-login-password --region "${AWS_REGION}" \
  | docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

echo ">> Tagging and pushing to ${ECR_URI}"
docker tag "${SRC_IMG}" "${ECR_URI}"
docker push "${ECR_URI}"

echo ">> Done. Image is at: ${ECR_URI}"
echo ">> Next: set the ECR repository policy so HealthOmics can pull (see 02_set_ecr_policy.sh)."
