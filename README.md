# Modular AWS EKS Platform with Terraform

> A portfolio project that builds a reusable, secure Amazon EKS platform for **dev** and **prod** using Terraform modules, S3 remote state, GitHub Actions with GitHub OIDC, IRSA, and Helm-managed add-ons.

![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.10-7B42BC?logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-ap--south--1-FF9900?logo=amazonaws&logoColor=white)
![Status](https://img.shields.io/badge/status-Phase%201%20of%208-yellow)
![Auth](https://img.shields.io/badge/AWS%20auth-OIDC%20%7C%20no%20static%20keys-2ea44f)

## Project status

**Only Phase 1 is implemented: the Terraform bootstrap for the S3 state bucket.**

The VPC, EKS, ECR, environment stacks, Helm add-ons, GitHub Actions workflows, application deployment and architecture documentation are **planned** and are not in this repository yet. This README describes both what exists today and the intended end state. Please do not run commands for phases that have not been added.

| Phase | Scope | Status |
|:-:|---|:-:|
| 1 | S3 state bucket bootstrap | ✅ Implemented |
| 2 | VPC module: 3 AZs, public/private subnets, IGW, NAT, routes, EKS subnet tags | 🗓️ Planned |
| 3 | EKS module: cluster, private managed node group, OIDC provider, Load Balancer Controller IRSA | 🗓️ Planned |
| 4 | ECR module: scan on push, lifecycle policy | 🗓️ Planned |
| 5 | dev and prod environment stacks | 🗓️ Planned |
| 6 | Helm add-ons: AWS Load Balancer Controller, metrics-server, Argo CD | 🗓️ Planned |
| 7 | GitHub Actions plan/apply workflows and GitHub OIDC role | 🗓️ Planned |
| 8 | Full setup, design, cost and evidence documentation | 🗓️ Planned |

> Update this table as each phase is merged. It is the source of truth for what the project can currently do.

## Table of contents

1. [Project goals](#project-goals)
2. [Architecture](#architecture)
3. [Repository layout](#repository-layout)
4. [Prerequisites and cost warning](#prerequisites-and-cost-warning)
5. [Phase 1: bootstrap remote state](#phase-1-bootstrap-remote-state)
6. [Understanding the bootstrap code](#understanding-the-bootstrap-code)
7. [After bootstrap](#after-bootstrap)
8. [Security decisions](#security-decisions)
9. [Cost and cleanup](#cost-and-cleanup)
10. [Troubleshooting](#troubleshooting)
11. [Screenshots checklist](#screenshots-checklist)
12. [Interview practice](#interview-practice)
13. [References](#references)

## Project goals

The completed project is intended to:

- Provision separate **dev** and **prod** EKS environments in `ap-south-1`.
- Use reusable Terraform modules for networking, Kubernetes, IAM and ECR.
- Keep each environment's Terraform state under its own S3 object key.
- Use S3 versioning, encryption, public-access blocking and Terraform's S3 lockfile (`use_lockfile = true`) for remote state.
- Authenticate GitHub Actions to AWS with **OIDC** instead of stored access keys.
- Use **IRSA** to give Kubernetes workloads only the AWS permissions they need.
- Install cluster add-ons with the Terraform Helm provider.
- Deploy the application from my existing CI/CD project onto EKS.
- Stay understandable, tagged, validated and easy to tear down.

## Architecture

Colour key for both diagrams: 🟩 **green** is implemented in this repository, 🟨 **yellow dashed** is planned and not built or deployed yet.

### Current workflow

Phase 1 code exists, but the S3 bucket is only created after you configure AWS credentials and run `terraform apply`.

```mermaid
flowchart LR
    Dev["👩‍💻 Developer machine"] -->|"aws sso login"| SSO["🔑 AWS SSO session<br/>short-lived credentials"]
    Dev --> Boot["📁 bootstrap/<br/>Terraform code"]
    SSO --> Boot
    Boot -->|"terraform plan then apply"| Bucket[("🪣 S3 state bucket<br/>versioned, encrypted,<br/>public access blocked,<br/>TLS only")]
    Bucket -.->|"future backends"| Envs["🧩 envs/dev and envs/prod"]
    Envs -.-> Platform["☸️ VPC + EKS + add-ons"]
    Platform -.-> CI["⚙️ GitHub Actions + OIDC"]

    classDef done fill:#d1fae5,stroke:#059669,stroke-width:2px,color:#064e3b
    classDef planned fill:#fef3c7,stroke:#d97706,stroke-width:2px,stroke-dasharray:6 4,color:#78350f
    class Dev,SSO,Boot done
    class Bucket,Envs,Platform,CI planned
```

### Target architecture (planned)

This shows the intended end state, **not** resources that currently exist.

```mermaid
flowchart TB
    PR["🔀 Pull request"] --> Checks
    Main["✅ Merge to main"] --> Apply

    subgraph GH["GitHub Actions (planned)"]
        Checks["fmt, validate, tflint,<br/>Trivy config scan, plan<br/>posted as PR comment"]
        Apply["apply job<br/>after environment approval"]
    end

    Checks -. "OIDC token" .-> Role
    Apply -. "OIDC token" .-> Role

    subgraph AWS["AWS account · ap-south-1"]
        Role["🔐 IAM role for CI<br/>trusts this repo only"]
        State[("🪣 S3 state<br/>one key per environment<br/>lockfile locking")]
        ECR[("📦 ECR<br/>scan on push<br/>lifecycle policy")]

        subgraph VPC["VPC · 3 Availability Zones"]
            subgraph Public["Public subnets"]
                ALB["⚖️ Load balancer"]
                NAT["🌐 NAT gateway<br/>single in dev"]
            end
            subgraph Private["Private subnets"]
                subgraph EKS["EKS cluster"]
                    Nodes["🖥️ Managed node group<br/>t3.medium"]
                    LBC["AWS Load Balancer<br/>Controller · IRSA"]
                    Metrics["metrics-server"]
                    Argo["Argo CD"]
                    App["🚀 Application pods"]
                end
            end
        end
    end

    Role --> State
    Role --> VPC
    ECR --> Nodes
    ALB --> App
    Argo -->|"syncs manifests"| App
    LBC --> ALB
    Nodes --> NAT

    classDef planned fill:#fef3c7,stroke:#d97706,stroke-width:2px,stroke-dasharray:6 4,color:#78350f
    class PR,Main,Checks,Apply,Role,State,ECR,ALB,NAT,Nodes,LBC,Metrics,Argo,App planned
```

### Intended network and cluster design

- One VPC spans **three Availability Zones**.
- **Public subnets** are for internet-facing load balancers; **private subnets** are for EKS worker nodes.
- The **dev** environment is intended to use a single NAT gateway to reduce cost.
- EKS managed node groups are intended to use `t3.medium` in private subnets. Final sizes and capacity must be confirmed in each environment's configuration before deployment.
- The cluster's OIDC provider will back **IRSA** for the AWS Load Balancer Controller.
- ECR will hold application images, with scan on push and a lifecycle policy.

These are design goals, not evidence that the infrastructure exists.

## Repository layout

Target layout as later phases are added (only `bootstrap/` and repo hygiene files exist today):

```
terraform-eks-platform/
├── .github/
│   └── workflows/
│       ├── terraform-plan.yml        # planned
│       └── terraform-apply.yml       # planned
├── bootstrap/                        # ✅ implemented
│   ├── main.tf
│   ├── outputs.tf
│   ├── variables.tf
│   ├── versions.tf
│   └── terraform.tfvars.example
├── modules/                          # planned
│   ├── ecr/
│   ├── eks/
│   ├── iam/
│   └── vpc/
├── envs/                             # planned
│   ├── dev/
│   └── prod/
├── docs/                             # planned
├── .gitignore
└── README.md
```

## Prerequisites and cost warning

### Before creating AWS resources

- An AWS account with **MFA** and an **IAM Identity Center (SSO)** profile.
- An **AWS Budget** with actual and forecast alerts, for example at 80% and 100% of a monthly amount. A budget alerts you; it does **not** cap or stop charges.
- A role allowed to create and configure the S3 bucket and its policy.
- Installed tools: Terraform `>= 1.10.0`, AWS CLI v2, Git.
- **No static AWS access keys** in Terraform, GitHub secrets or repository files.

### Sign in with AWS SSO

Replace `eks-platform` with your own AWS CLI profile name.

```powershell
aws sso login --profile eks-platform
$env:AWS_PROFILE = "eks-platform"
aws sts get-caller-identity
```

```bash
# macOS / Linux equivalent
aws sso login --profile eks-platform
export AWS_PROFILE=eks-platform
aws sts get-caller-identity
```

The last command should show the account and role you are using. **Confirm it is the intended account before applying anything.**

## Phase 1: bootstrap remote state

The bootstrap creates a globally named S3 bucket for later Terraform state. It does **not** create EKS and does **not** configure a remote backend for its own state. Its state is local at first, which avoids the chicken-and-egg problem of needing the bucket before the bucket exists.

### 1. Configure the bucket name

```powershell
Set-Location .\bootstrap
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
```

Set a globally unique name:

```hcl
aws_region        = "ap-south-1"
state_bucket_name = "<your-unique-prefix>-eks-tfstate-<account-id>-ap-south-1"
```

The real `terraform.tfvars` is excluded by `.gitignore`. Do not commit it.

### 2. Format, validate, review and apply

```bash
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

Expected results:

| Command | Expected outcome |
|---|---|
| `terraform init` | Installs the AWS provider and creates or updates `.terraform.lock.hcl` (commit this file) |
| `terraform fmt -check -recursive` | No formatting changes reported |
| `terraform validate` | Configuration is valid |
| `terraform plan` | **Five** resources to add: bucket, versioning, default encryption, public-access block, TLS-only bucket policy |
| `terraform apply` | Creates them and prints the bucket name, ARN and region |

Read the plan before applying. Nothing is created in AWS until you run `terraform apply`.

## Understanding the bootstrap code

| File | Purpose |
|---|---|
| `versions.tf` | Terraform and provider constraints, AWS region, default tags |
| `variables.tf` | Validated inputs: region, globally unique bucket name, tags |
| `main.tf` | Bucket, versioning, encryption, public-access block, TLS-only policy |
| `outputs.tf` | Values later phases need for backends and IAM policies |
| `terraform.tfvars.example` | Safe-to-commit template; copy to `terraform.tfvars` |
| `.gitignore` | Excludes local state, plans, generated Terraform files and real variable files |

### Terraform and provider constraints

- `required_version = ">= 1.10.0, < 2.0.0"` needs Terraform 1.10 or later but blocks an unreviewed jump to 2.x.
- The AWS provider is pinned with `~> 5.0`: 5.x updates are allowed, 6.x is not.
- `.terraform.lock.hcl` records the exact provider build and checksums for repeatable runs.
- The provider's `default_tags` block puts project, environment and management tags on every resource it creates.

### Input variables

- `aws_region` defaults to and validates `ap-south-1`.
- `state_bucket_name` is required because S3 names are globally unique. Validation checks length and allowed characters and rejects common invalid dot/hyphen patterns.
- `tags` keeps resource tagging consistent.

### Bucket and security settings

`aws_s3_bucket.terraform_state` creates the bucket with `force_destroy = false`, so Terraform will not silently empty it on destroy. The related resources reference the bucket ID, which gives Terraform the correct ordering:

- **Versioning** keeps object history so an accidentally overwritten state can be recovered.
- **Server-side encryption** enables S3-managed AES-256 for stored objects.
- **Public access block** turns on all four protections.
- **TLS-only policy** denies any request not made over secure transport, for both the bucket and its objects.

These settings protect the bucket but grant nobody access to it. Later phases must add narrowly scoped IAM permissions for Terraform and GitHub Actions.

## After bootstrap

Later environment stacks will use this bucket. The intended design is one state key per environment, for example `envs/dev/terraform.tfstate` and `envs/prod/terraform.tfstate`, with `use_lockfile = true` for S3-native locking. The exact backend blocks will be added alongside the environment stacks.

Do **not** migrate the bootstrap's own state into the bucket it creates. Keep its local state file private, and never commit state or plan files because they can contain sensitive infrastructure data.

### Planned GitHub Actions flow

1. A pull request runs formatting checks, validation, linting, an IaC security scan and `terraform plan`, with a plan summary posted to the PR.
2. A merge to `main` triggers an apply job that targets a protected GitHub Environment, so a required approval happens before the apply runs.
3. Both workflows use **GitHub OIDC** to get short-lived AWS credentials, and AWS trusts only the intended repository and workflow context.

These workflows and trust policies are **not present yet**.

## Security decisions

- **No static AWS keys.** Local work uses the AWS CLI credential chain (preferably SSO); future CI will use OIDC and short-lived credentials.
- **IRSA (planned).** Kubernetes service accounts get only the permissions their workload needs, not the broad node role.
- **Remote state safeguards.** Versioning, encryption, public-access blocking and TLS-only access are in the bootstrap; per-environment keys and locking come with the environment stacks.
- **Plan before apply.** Review every change before creating billable infrastructure.
- **Protected production apply (planned).** Production applies will need a GitHub Environment approval.
- **Never commit** `terraform.tfvars`, state, saved plans, AWS credentials, kubeconfig files or application secrets.

## Cost and cleanup

EKS control planes, EC2 nodes, NAT gateways, load balancers and data transfer all cost money, and an idle cluster still does. The target design uses one NAT gateway in dev and small `t3.medium` nodes to limit, not eliminate, cost.

- Estimate costs in the **AWS Pricing Calculator** and set the Budget alert before deploying.
- Check resource counts and sizes in every plan.
- Do not assume dev is free.

When the infrastructure phases exist, destroy in dependency order: application and add-ons, then EKS, then networking and other environment resources. **Keep the bootstrap bucket and its state until all environment infrastructure is gone.**

The bucket has `force_destroy = false` on purpose. If you remove it later, first confirm no state or recovery version is needed, because emptying a bucket and its version history is deliberate and may be irreversible.

## Troubleshooting

| Symptom | Likely cause | What to check |
|---|---|---|
| `BucketAlreadyExists` | The S3 name is taken globally | Pick another lowercase unique name in `terraform.tfvars`, then plan again |
| `Unable to locate credentials` or SSO errors | No active CLI credentials or expired session | Run `aws sso login --profile eks-platform`, set `AWS_PROFILE`, verify with `aws sts get-caller-identity` |
| `AccessDenied` on apply | The active role lacks S3 permissions | Confirm account and role, then request the least-privilege S3 permissions the bootstrap needs |
| Validation rejects the bucket name | Name breaks S3 rules or project validation | Use 3 to 63 lowercase letters, digits, dots or hyphens, starting and ending with a letter or digit |
| Destroy fails because the bucket is not empty | State objects or old versions remain | This is deliberate protection; confirm nothing is needed before manually removing contents |

## Screenshots checklist

Capture these only after doing the relevant phase.

- [ ] `terraform plan` for the bootstrap showing the resources to add
- [ ] S3 bucket properties showing versioning and default encryption
- [ ] S3 Block Public Access settings enabled
- [ ] Later: dev and prod VPC and EKS resources, with account IDs and sensitive details hidden
- [ ] Later: GitHub Actions plan output and the approval-gated apply run
- [ ] Later: the application reachable through the configured ingress

Never include access keys, session tokens, kubeconfig credentials, application secrets or unredacted account details in screenshots.

## Interview practice

1. Why does the bootstrap use local state first instead of the S3 backend it is creating?
2. How do S3 versioning and `use_lockfile = true` solve different state-management problems?
3. How do GitHub OIDC and Kubernetes IRSA each give AWS access without long-lived credentials?

## References

Add the sources you actually used here, for example the official Terraform AWS provider documentation, AWS EKS documentation and any public repositories or tutorials you studied. Credit them.

## Author

**Aryan** · [LinkedIn](https://linkedin.com/in/aryannchaudhary) · [GitHub](https://github.com/wth-aryan)
