#!/usr/bin/env bash
set -euo pipefail

REGION="us-east-1"
ACCOUNT_ID="548150533884"
REPO_URI="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com/webapp-dev"
IMAGE_TAG="latest"

echo "Logging in to ECR..."
aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "Building frontend image from ./frontend..."
docker buildx build \
  --platform linux/amd64,linux/arm64 \
  -t "${REPO_URI}:${IMAGE_TAG}" \
  --push \
  ./frontend

echo "Image pushed successfully: ${REPO_URI}:${IMAGE_TAG}"
