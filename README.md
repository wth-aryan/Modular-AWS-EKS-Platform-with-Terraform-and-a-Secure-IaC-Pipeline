# Modular AWS EKS Platform with Terraform

A portfolio project for building a reusable, secure AWS EKS platform for
development and production. The target design uses Terraform modules, S3
remote state, GitHub Actions with GitHub OIDC, IRSA, and Helm-managed cluster
add-ons.

> **Project status:** This repository currently contains **Phase 1 only**: the
> Terraform bootstrap for the S3 state bucket. The VPC, EKS, ECR, environment
> stacks, Helm add-ons, GitHub Actions workflows, application deployment, and
> architecture documentation are planned work and are not implemented yet.
> This README describes both the current bootstrap and the intended end state;
> don't run commands for phases that have not been added.

## Table of contents

- [Project goals](#project-goals)
- [Architecture overview](#architecture-overview)
- [Implementation status and planned layout](#implementation-status-and-planned-layout)
- [Prerequisites and AWS cost warning](#prerequisites-and-aws-cost-warning)
- [Phase 1: Bootstrap remote state storage](#phase-1-bootstrap-remote-state-storage)
- [Understanding the bootstrap code](#understanding-the-bootstrap-code)
- [After bootstrap](#after-bootstrap)
- [Security decisions](#security-decisions)
- [Cost and cleanup](#cost-and-cleanup)
- [Troubleshooting](#troubleshooting)
- [Screenshots checklist](#screenshots-checklist)
- [Interview practice](#interview-practice)

## Project goals

The completed project is intended to:

- Provision separate `dev` and `prod` EKS environments in `ap-south-1`.
- Use reusable Terraform modules for networking, Kubernetes, IAM, and ECR.
- Keep each environment's Terraform state in a separate S3 object key.
- Use S3 versioning, encryption, public-access blocking, and Terraform's S3
  lockfile mechanism (`use_lockfile = true`) for remote state.
- Authenticate GitHub Actions to AWS with OIDC instead of stored AWS access
  keys.
- Use IAM Roles for Service Accounts (IRSA) to grant AWS permissions to
  Kubernetes workloads that need them.
- Install cluster add-ons using the Terraform Helm provider.
- Deploy the application from the existing CI/CD project onto EKS.
- Keep the infrastructure understandable, tagged, validated, and straightforward
  to tear down when it is no longer needed.

## Architecture overview

### Current project flow

This flow diagram separates what is implemented in this repository from what
is planned. **Phase 1 Terraform code exists, but the AWS bucket is not yet
deployed**; it will be created only after you configure AWS credentials and run
`terraform apply`.

```mermaid
flowchart LR
    Developer[Developer] --> Config[bootstrap Terraform files<br/>Implemented]
    Credentials[AWS CLI SSO credentials] --> Terraform[Terraform CLI]
    Config --> Terraform
    Terraform --> Review[terraform plan<br/>Review changes]
    Review -->|User approves apply| Apply[terraform apply]
    Apply --> Bucket[AWS S3 state bucket<br/>Not deployed yet]
    Apply --> LocalState[Local bootstrap state<br/>Created by Terraform]
    Config --> Security[Versioning, encryption,<br/>public access block, TLS policy]
    Bucket -. Later phase .-> DevState[Dev remote state key<br/>Planned]
    Bucket -. Later phase .-> ProdState[Prod remote state key<br/>Planned]
    DevState -. Planned .-> Platform[VPC, EKS, ECR and add-ons]
    ProdState -. Planned .-> Platform

    classDef implemented fill:#e7f5e8,stroke:#27823b,color:#111
    classDef pending fill:#fff3cd,stroke:#b58900,color:#111,stroke-dasharray:5 5
    class Config,Terraform,Review,Apply,Security implemented
    class Bucket,LocalState,DevState,ProdState,Platform pending
```

In the diagram, green nodes represent the current Phase 1 workflow and
configuration code; yellow dashed nodes or edges represent AWS resources not
yet deployed or later phases not implemented. The AWS CLI SSO node is a
credential method you configure locally, not a credential stored in this
repository.

### Target architecture

The diagram below shows the **intended end state**, not resources already
deployed. The GitHub Actions workflows and all platform components apart from
the Phase 1 bootstrap Terraform configuration are planned.

```mermaid
flowchart TD
    Dev[Developer] --> Repo[GitHub repository]
    Repo --> PR[Pull request]
    PR --> Plan[GitHub Actions plan workflow]
    Plan --> OIDC[GitHub OIDC identity]
    OIDC --> AWSRole[AWS deployment role]
    AWSRole --> PlanResult[Terraform plan and PR comment]

    Repo --> Merge[Merge to main]
    Merge --> Apply[Approval-gated apply workflow]
    Apply --> Environment[GitHub Environment approval]
    Environment --> OIDC
    AWSRole --> Terraform[Terraform dev or prod stack]

    Terraform --> State[S3 remote state<br/>versioned, encrypted, locked]
    Terraform --> VPC[VPC module<br/>public and private subnets]
    VPC --> EKS[EKS cluster and private managed nodes]
    Terraform --> ECR[ECR repositories]
    EKS --> IRSA[IRSA role]
    IRSA --> LBC[AWS Load Balancer Controller]
    EKS --> Addons[Helm add-ons<br/>metrics-server and Argo CD]
    ECR --> App[Application image]
    Addons --> App
    App --> Ingress[Load balancer and application ingress]
```

### Intended network and cluster design

- A VPC spans three Availability Zones.
- Public subnets are intended for internet-facing load balancers; private
  subnets are intended for EKS worker nodes.
- The dev environment is intended to use one NAT Gateway to reduce cost.
- EKS managed node groups are intended to use `t3.medium` instances in private
  subnets. Actual instance sizes and desired capacity must be confirmed in the
  environment configuration before deployment.
- The EKS cluster OIDC provider will be used to configure IRSA for the AWS Load
  Balancer Controller.
- ECR will store application images, with image scanning on push and a
  lifecycle policy to limit old images.

These are design goals, not evidence that the infrastructure currently exists.

## Implementation status and planned layout

| Phase | Scope | Status |
|---|---|---|
| 1 | S3 state bucket bootstrap | Implemented |
| 2 | VPC module: three AZs, public/private subnets, IGW, NAT, routes, EKS subnet tags | Planned |
| 3 | EKS module: cluster, private managed node group, OIDC, Load Balancer Controller IRSA | Planned |
| 4 | ECR module: scan on push and lifecycle policy | Planned |
| 5 | Dev and prod environment stacks | Planned |
| 6 | Helm add-ons: AWS Load Balancer Controller, metrics-server, Argo CD | Planned |
| 7 | GitHub Actions plan/apply workflows and GitHub OIDC role | Planned |
| 8 | Full setup, design, cost, and evidence documentation | Planned |

Target repository layout as later phases are implemented:

```text
terraform-eks-platform/
├── .github/
│   └── workflows/
│       ├── terraform-plan.yml
│       └── terraform-apply.yml
├── bootstrap/
│   ├── main.tf
│   ├── outputs.tf
│   ├── variables.tf
│   └── versions.tf
├── modules/
│   ├── ecr/
│   ├── eks/
│   ├── iam/
│   └── vpc/
├── envs/
│   ├── dev/
│   └── prod/
├── docs/
└── README.md
```

Each module and environment will have its own Terraform configuration files as
appropriate. The exact module interfaces and environment sizing will be
documented when those phases are implemented.

## Prerequisites and AWS cost warning

### Before creating AWS resources

1. Use an AWS account with MFA and an IAM Identity Center (SSO) profile.
2. Create an AWS Budget and configure actual and forecast alerts before
   deploying anything. For example, alert at 80% and 100% of a monthly budget.
   **A budget alerts you; it does not cap or stop AWS charges.**
3. Use an AWS role with permissions to create and configure the S3 bucket and
   its policy.
4. Install:
   - Terraform `>= 1.10.0`
   - AWS CLI v2
   - Git
5. Do not configure static AWS access keys in Terraform, GitHub secrets, or
   repository files.

### Sign in with AWS SSO

Replace `eks-platform` with the name of your configured AWS CLI profile:

```powershell
aws sso login --profile eks-platform
$env:AWS_PROFILE = "eks-platform"
aws sts get-caller-identity
```

The identity command should return the AWS account and role identity currently
in use. Confirm it is the intended account before applying Terraform.

## Phase 1: Bootstrap remote state storage

The bootstrap creates a globally named S3 bucket for later Terraform state.
It does **not** create an EKS cluster or configure a remote backend for its own
state. The bootstrap state is local initially, avoiding the circular
dependency of needing the bucket before the bucket can be created.

### Configure the bucket name

From PowerShell:

```powershell
Set-Location C:\Users\Aryan\Desktop\terraform\terraform-eks-platform\bootstrap
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
```

Set a globally unique name in `terraform.tfvars`, for example:

```hcl
aws_region        = "ap-south-1"
state_bucket_name = "learnsphere-eks-tfstate-123456789012-ap-south-1"
```

Replace the example account number and ensure no other AWS customer already
uses the bucket name. The real `terraform.tfvars` is excluded by `.gitignore`;
do not commit it.

### Format, validate, review, and apply

```powershell
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

Expected outcomes:

- `terraform init` installs the AWS provider and creates or updates
  `.terraform.lock.hcl`. Commit this lock file to pin the selected provider
  build.
- `terraform fmt -check -recursive` reports no formatting changes.
- `terraform validate` reports that the configuration is valid.
- `terraform plan` should show five resources to add: the S3 bucket, versioning,
  default encryption, public-access block, and TLS-only bucket policy.
- `terraform apply` creates those resources and prints the bucket name, ARN, and
  region as outputs.

Read the plan before applying. AWS resources are created only when you run
`terraform apply`.

### What each bootstrap file is for

- [`bootstrap/versions.tf`](bootstrap/versions.tf) sets the supported Terraform
  version range, AWS provider source and version range, AWS region, and default
  tags.
- [`bootstrap/variables.tf`](bootstrap/variables.tf) defines and validates the
  region, globally unique bucket name, and project tags.
- [`bootstrap/main.tf`](bootstrap/main.tf) creates the bucket, enables
  versioning and server-side encryption, blocks public access, and denies
  requests without TLS.
- [`bootstrap/outputs.tf`](bootstrap/outputs.tf) prints values needed to
  configure later environment backends and IAM policies.
- [`bootstrap/terraform.tfvars.example`](bootstrap/terraform.tfvars.example)
  provides a safe-to-commit template. Copy it to `terraform.tfvars` and set
  your bucket name.
- [`.gitignore`](.gitignore) excludes local state, plans, generated Terraform
  files, and real variable files.

## Understanding the bootstrap code

### Terraform and provider constraints

In `versions.tf`, `required_version = ">= 1.10.0, < 2.0.0"` requires Terraform
1.10 or later but does not permit an unreviewed Terraform 2.x upgrade.
`version = "~> 5.0"` permits AWS provider 5.x updates but not provider 6.x.
The generated `.terraform.lock.hcl` records the exact provider selection and
checksums used for repeatable runs.

The AWS provider uses `var.aws_region`; its `default_tags` block attaches the
project, environment, and management tags to resources created by this
configuration.

### Input variables

`aws_region` defaults to and validates `ap-south-1` to keep the project in its
chosen region. `state_bucket_name` is required because S3 bucket names are
globally unique. Its validation checks the length and allowed characters and
rejects common invalid dot/hyphen sequences. `tags` gives this bootstrap a
consistent set of default resource tags.

### S3 bucket and security settings

`aws_s3_bucket.terraform_state` creates the bucket. `force_destroy = false`
means Terraform will not silently empty it when asked to destroy it.

The related resources refer to the bucket ID, so Terraform can establish their
dependency ordering:

- `aws_s3_bucket_versioning` enables object version history, which helps
  recover a previous state after an accidental overwrite.
- `aws_s3_bucket_server_side_encryption_configuration` enables S3-managed
  AES-256 encryption for stored objects.
- `aws_s3_bucket_public_access_block` enables all four public-access
  protections.
- `aws_s3_bucket_policy.require_tls` denies S3 requests made without secure
  transport. Its resource list covers the bucket and its objects.

These settings protect the bucket, but do not grant users access to it. Later
phases must configure narrowly scoped IAM permissions for Terraform and GitHub
Actions.

## After bootstrap

Later environment configurations will use the S3 bucket created here. The
intended remote state design is a separate key per environment, such as
`envs/dev/terraform.tfstate` and `envs/prod/terraform.tfstate`, with
`use_lockfile = true` for S3-native Terraform state locking. The exact backend
configuration will be added alongside the environment stacks.

Do not move the bootstrap state into the bucket it creates as part of this
phase. Keep its local state file safe and private. Never commit state files or
plan files: they can contain sensitive infrastructure data.

The planned GitHub Actions flow is:

1. A pull request runs formatting checks, validation, linting, an IaC security
   scan, and a Terraform plan. The workflow will post a plan summary to the
   pull request.
2. On merge to `main`, an apply workflow will target a protected GitHub
   Environment. A required approval must happen before the apply job runs.
3. Both workflows will use GitHub OIDC to obtain short-lived AWS credentials.
   AWS will trust only the intended repository and workflow context.

These workflows and trust policies are not present yet.

## Security decisions

- **No static AWS keys:** The local bootstrap uses the AWS CLI credential
  chain (preferably SSO). The future CI pipeline will use OIDC and short-lived
  credentials.
- **IRSA:** Planned Kubernetes service accounts will receive only the AWS
  permissions their workloads need, rather than inheriting broad node-role
  permissions.
- **Remote state safeguards:** The bootstrap enables versioning, encryption,
  public-access blocking, and TLS-only access. Later environment states will
  use distinct keys and Terraform locking.
- **Plan before apply:** Review the proposed changes before creating or
  changing billable infrastructure.
- **Protected production apply:** Production applies are intended to require
  a GitHub Environment approval.
- **Avoid committing sensitive generated files:** Do not commit `terraform.tfvars`,
  state, saved plans, AWS credentials, kubeconfig files, or application
  secrets.

## Cost and cleanup

EKS control planes, EC2 worker nodes, NAT Gateways, load balancers, and data
transfer can all incur charges. Even an otherwise idle cluster may cost money.
The target design uses one NAT Gateway in dev and small `t3.medium` worker nodes
to limit—but not eliminate—cost.

Before deploying, estimate costs in AWS Pricing Calculator and create the
Budget alert described above. Review resource counts and sizes in every plan.
Do not assume the dev environment is free.

When infrastructure phases are implemented, destroy resources in dependency
order: application and add-ons, EKS, then networking and other environment
resources. Preserve the bootstrap bucket and state until you are certain all
environment infrastructure is removed and no longer needs its state.

The bootstrap bucket has `force_destroy = false`, intentionally preventing an
automatic deletion while objects remain. If you choose to remove it later,
first ensure no Terraform state or recovery version is needed. Removing bucket
contents and historical versions is a deliberate, potentially irreversible
operation.

## Troubleshooting

| Symptom | Likely cause | What to check |
|---|---|---|
| `BucketAlreadyExists` | The chosen S3 name is globally taken | Choose another lowercase, globally unique name in `terraform.tfvars`, then plan again. |
| `Unable to locate credentials` or SSO errors | No active CLI credentials or expired SSO session | Run `aws sso login --profile eks-platform`, set `AWS_PROFILE`, and verify with `aws sts get-caller-identity`. |
| `AccessDenied` during apply | The active AWS role lacks required S3 permissions | Confirm the account and role, then request the least-privilege S3 permissions required for the bootstrap. |
| Validation rejects the bucket name | Name violates S3 naming rules or the project validation | Use 3-63 lowercase letters, digits, dots, or hyphens; start and end with a letter or digit. |
| Destroy fails because the bucket is not empty | State objects or previous versions still exist | This is deliberate protection. Confirm that no state or history is needed before manually removing contents. |

## Screenshots checklist

Capture screenshots as evidence only after performing the relevant phase:

- [ ] Terraform plan for the bootstrap showing the resources to be added.
- [ ] AWS S3 bucket properties showing versioning and default encryption.
- [ ] S3 Block Public Access settings enabled.
- [ ] Later: dev/prod VPC and EKS resources, with account identifiers and
  sensitive details obscured where appropriate.
- [ ] Later: GitHub Actions plan output and approval-gated apply run.
- [ ] Later: application reachable through the configured ingress.

Never include access keys, session tokens, kubeconfig credentials, private
application secrets, or unredacted sensitive account details in screenshots.

## Interview practice

1. Why does the bootstrap use local state initially instead of configuring the
   S3 backend it is responsible for creating?
2. How do S3 versioning and Terraform's `use_lockfile = true` solve different
   state-management problems?
3. How will GitHub OIDC and Kubernetes IRSA each provide AWS access without
   storing long-lived credentials?
