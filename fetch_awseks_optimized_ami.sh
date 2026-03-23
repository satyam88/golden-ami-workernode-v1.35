#!/usr/bin/env bash
set -euo pipefail

REGION="ap-south-1"
EKS_VERSION="${EKS_VERSION:-1.35}"   # read from env, fallback to 1.35
OS="amazon-linux-2023"

AMI_ID=$(aws ssm get-parameter \
  --name "/aws/service/eks/optimized-ami/${EKS_VERSION}/${OS}/x86_64/standard/recommended/image_id" \
  --region "${REGION}" \
  --query "Parameter.Value" \
  --output text)

echo "Resolved AMI: ${AMI_ID} (EKS ${EKS_VERSION})"

# Save to txt for reference
echo "${AMI_ID}" > default_aws_eks_optimised_ami.txt

# Inject into packer file — works on both Linux and macOS
if sed --version 2>&1 | grep -q GNU; then
  sed -i "s|source_ami *= *\"ami-[a-z0-9]*\"|source_ami = \"${AMI_ID}\"|" golden-ami-workernode.pkr.hcl
else
  sed -i '' "s|source_ami *= *\"ami-[a-z0-9]*\"|source_ami = \"${AMI_ID}\"|" golden-ami-workernode.pkr.hcl
fi

echo "Updated golden-ami-workernode.pkr.hcl with source_ami = ${AMI_ID}"