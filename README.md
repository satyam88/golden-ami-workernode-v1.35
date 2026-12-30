# Golden AMI for Amazon EKS worker nodes

Builds a patched, hardened machine image (AMI) for Amazon EKS worker nodes, using **Packer** and **GitHub Actions**.

It starts from the latest AWS EKS-optimized Amazon Linux 2023 image, so every build picks up the current AWS base image and security updates.

## How it works

```mermaid
flowchart LR
    A[GitHub Actions] --> B[Look up the latest<br/>EKS-optimized AMI in SSM]
    B --> C[packer validate]
    C --> D[Temporary EC2 instance]
    D --> E[Patch, tune and harden]
    E --> F[Golden AMI]
```

## What goes into the image

| Step | What it does |
|---|---|
| Patching | Installs the latest security updates with `dnf` |
| Kernel settings | IP forwarding, bridge traffic through iptables, larger connection tracking table, more file watches, swappiness set to 0 |
| Kernel modules | Loads `br_netfilter`, `overlay` and `nf_conntrack` at boot |
| SSH hardening | No root login, no empty passwords, no X11 forwarding, idle connection checks every 5 minutes |
| Monitoring and access | Enables the Amazon CloudWatch agent and the AWS Systems Manager (SSM) agent |
| Cleanup | Removes SSH host keys, authorized keys, logs and shell history |

The root volume is a 20 GB encrypted `gp2` disk.

## Files

| File | Purpose |
|---|---|
| `golden-ami-workernode.pkr.hcl` | Packer template |
| `fetch_awseks_optimized_ami.sh` | Finds the latest EKS-optimized AMI and writes its ID into the template |
| `default_aws_eks_optimised_ami.txt` | The base AMI ID found by the last run of the script |
| `.github/workflows/build_golden_ami_k8s_workernode.yaml` | Build workflow |

## Build with GitHub Actions

Add these repository secrets:

| Secret | Purpose |
|---|---|
| `AWS_ACCESS_KEY_ID` | AWS access key allowed to read SSM parameters and build AMIs |
| `AWS_SECRET_ACCESS_KEY` | Its secret key |

The workflow runs on every push to `master`. You can also start it by hand with these inputs:

| Input | Default | Purpose |
|---|---|---|
| `eks_version` | `1.35` | Kubernetes version of the base image |
| `dry_run` | `false` | Validate the template without building an AMI |

When the build finishes, the new AMI ID is shown in the run summary and saved as the `ami-id` artifact.

## Build from your computer

You need Packer, the AWS CLI and AWS credentials.

```bash
export EKS_VERSION=1.35
./fetch_awseks_optimized_ami.sh
packer init golden-ami-workernode.pkr.hcl
packer validate golden-ami-workernode.pkr.hcl
packer build -var "eks_version=$EKS_VERSION" golden-ami-workernode.pkr.hcl
```

The new image is named `golden-ami-eks-worker-<version>-<timestamp>` and is created in `ap-south-1` (Mumbai).

> A build starts a temporary EC2 instance and stores a snapshot, so it has a small AWS cost.

## Use the image

Put the new AMI ID in the launch template of your EKS node group. Then roll the nodes one group at a time.

## Possible improvements

- Sign in to AWS with OIDC instead of stored access keys
- Scan the image against the CIS Benchmark before release
- Move the root volume from `gp2` to `gp3`
