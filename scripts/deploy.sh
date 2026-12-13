#!/usr/bin/env bash
set -euo pipefail

# Terraform supplies one platform for ECS. Local builds never log in or push.
case "${1-}" in
  --load)
    [[ $# == 3 ]] || { echo "Usage: $0 --load linux/amd64|linux/arm64 IMAGE" >&2; exit 2; }
    output=--load
    platform=$2
    image=$3
    ;;
  --push)
    [[ $# == 1 ]] || exit 2
    output=--push
    platform=${FRONTEND_PLATFORM:?Missing Terraform platform}
    image=${FRONTEND_IMAGE:?Missing ECR image}
    region=${FRONTEND_REGION:?Missing ECR region}
    ;;
  "")
    [[ $# == 0 ]] || exit 2
    # Preserve the existing standalone dual-platform ECR publication.
    REGION="us-east-1"
    ACCOUNT_ID="548150533884"
    REPO_URI="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com/webapp-dev"
    IMAGE_TAG="latest"
    output=--push
    platform=linux/amd64,linux/arm64
    image="${REPO_URI}:${IMAGE_TAG}"
    region=$REGION
    ;;
  *) echo "Unknown mode: $1" >&2; exit 2 ;;
esac

if [[ $# != 0 && "$platform" != linux/amd64 && "$platform" != linux/arm64 ]]; then
  echo "Expected linux/amd64 or linux/arm64" >&2
  exit 2
fi

if [[ $output == --push ]]; then
  aws ecr get-login-password --region "$region" \
    | docker login --username AWS --password-stdin "${image%%/*}"
fi

docker buildx build --platform "$platform" "$output" --tag "$image" ./frontend
