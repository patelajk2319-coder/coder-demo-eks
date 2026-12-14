# Coder on EKS

Deploys the Coder platform on Amazon Elastic Kubernetes Service: EKS, Amazon RDS for PostgreSQL, AWS Secrets Manager, and the Coder server itself, with full audit logging — plus a second, peered team EKS cluster with its own external Coder provisioner, for workspaces that build away from the control plane. This is the one-time platform bootstrap — re-run `infra`/`coder` only for infra changes or version upgrades, not routinely.

Workspaces, agent templates, and AI task provisioning live in a separate repo (if you have one) — this repo owns the platform layer only.

## Prerequisites

### AWS Requirements
- Active AWS account
- AWS CLI configured — either an SSO profile in `~/.aws/config` (`AWS_PROFILE=<profile>` in `.env`; `task login` opens the browser and authenticates automatically) or static credentials
- Admin-level IAM permissions to create VPC, EKS, RDS, Secrets Manager, CloudWatch, and IAM resources in the target account (the deploying identity needs `iam:*` for role/OIDC-provider management — a PowerUser-style policy without IAM access will not work)

### Required Tools (install via Homebrew)
```bash
brew install terraform awscli kubectl jq go-task coder shellcheck
```

## Configuration

Copy `.env.example` to `.env`.

**You fill in:**

| Variable Name | Description |
|----------------|-------------|
| `AWS_PROFILE` | Your AWS CLI profile |
| `CODER_ADMIN_EMAIL` | Coder admin login email (defaults to `admin@coder.demo`) |
| `CODER_ADMIN_PASSWORD` | Coder admin login password |
| `TF_VAR_postgres_admin_password` | RDS admin password |
| `GITHUB_OAUTH_CLIENT_ID` | GitHub OAuth App client ID (see below) |
| `GITHUB_OAUTH_CLIENT_SECRET` | GitHub OAuth App client secret (see below) |

**Written by the deploy scripts — leave blank:**

| Variable Name | Description |
|----------------|-------------|
| `CODER_ACCESS_URL` | Internal NLB hostname Coder is reachable at — written by `task coder` |
| `CODER_API_TOKEN` | API token for the `coderd` Terraform provider — written by `task init`, re-minted if the old one stops authenticating |
| `EKS_CLUSTER_NAME` | The platform EKS cluster's name — written by `task infra` |
| `RDS_ENDPOINT` | The RDS instance's connection endpoint — written by `task infra` |
| `RDS_DATABASE` | The Coder database name — written by `task infra` |
| `RDS_ADMIN_USERNAME` | The RDS admin username — written by `task infra` |
| `TEAM_EKS_CLUSTER_NAME` | The team EKS cluster's name — written by `task infra` |

The platform cluster's region is fixed to `eu-west-1` in Terraform, not a
variable — your `AWS_PROFILE` must resolve to that region. The team cluster's
region (`eu-west-2`, deliberately different so the two VPCs need real
peering) is explicit everywhere it's used, so it doesn't depend on your
profile's default region.

GitHub external auth uses device flow (a code entered at
`github.com/login/device`), not a redirect — enable "Device Flow" on the
GitHub OAuth App's settings page or authorization will fail.

## Node Pools

Each EKS cluster has its own dedicated node pools, each labeled *and* tainted
so nothing lands there without a matching `nodeSelector` + toleration.
Workspace pods aren't scheduled on the platform cluster at all — they run on
the team cluster's `workspaces` pool.

**Platform cluster** (`terraform/core-infra/main.tf`):

| Pool | Function | Runs | Instance type |
|------|----------|------|----------------|
| `coderd` | Static control plane, per [Coder's validated-architectures guidance](https://coder.com/docs/admin/infrastructure/validated-architectures) | Coder server only (2 replicas, 1 vCPU/2Gi request, 2 vCPU/4Gi limit each — requests below limits so a rollout's surge pod has room) | `m6i.xlarge` |
| `system` | Everything the EKS cluster itself needs to run, kept separate so a misbehaving controller can't starve `coderd` | ALB controller, EBS CSI controller, CoreDNS, Secrets Store CSI driver | `m6i.large` |

**Team cluster** (`terraform/cluster/team/eks.tf`):

| Pool | Function | Runs | Instance type |
|------|----------|------|----------------|
| `system` | Same role as the platform's `system` pool, on this cluster | CoreDNS, EBS CSI controller | `m6i.large` |
| `provisioner` | Isolated from the workspace pods it builds | The external Coder provisioner daemon only | `m6i.large` |
| `workspaces` | Actual workspace compute | Workspace pods (template repos schedule onto it via a matching `nodeSelector`/`tolerations`) | `m6i.2xlarge` |

## Premium License (optional)

Optional: drop a Coder Premium license at `licence.lic` before
`task init`, or run `task coder-config` afterwards to apply it. Without one,
Coder runs on the open-source feature set.

Check what's currently applied with:
```bash
coder licenses list
```

## Quick Start

### 1. Clone the Repository
```bash
git clone https://github.com/patelajk2319-coder/coder-demo-eks.git
cd coder-demo-eks
```

### 2. Create `.env` File
```bash
cp .env.example .env
```

Fill in the values described in [Configuration](#configuration) above — at minimum:
```env
CODER_ADMIN_PASSWORD=<your-secure-password>
TF_VAR_postgres_admin_password=<your-secure-password>
```

### 3. Deploy the Stack
```bash
task login  # Validate AWS credentials
task up     # Deploy everything: infra + coder + init (see Available Commands below)
```

### 4. Access Coder

Coder's LoadBalancer is internal-only (VPC-private) — nothing about this stack is reachable from the public internet. Reach it via port-forward:

```bash
task port-forward   # forwards localhost:8080 -> Coder, foreground (Ctrl-C to stop)
```

Then open `http://localhost:8080` in a browser and log in with
`CODER_ADMIN_EMAIL` / `CODER_ADMIN_PASSWORD` from your `.env`.

Run `task info` to see the internal access URL, admin credentials, and cluster state.

### Known gap: GitHub external auth's "Login with GitHub" button

The create-workspace page's "Login with GitHub" button opens a popup at the
coderd-configured `CODER_ACCESS_URL` — the internal NLB hostname, unreachable
from a browser outside the VPC — so it renders blank. This is a coderd
frontend gap (the button isn't device-flow aware; confirmed against
`coder/coder` v2.39.5 source), not a misconfiguration here, and it only
surfaces because `CODER_ACCESS_URL` is deliberately internal-only.

Workaround: open `http://localhost:8080/external-auth/github` directly in the
same tab (via `task port-forward`) instead of clicking the button — that route
renders the device-code flow inline and works fine.

In production this wouldn't come up: real deployments reach `CODER_ACCESS_URL`
through a VPN (AWS Client VPN, Direct Connect, etc.) plus a private Route 53
hosted zone, so the browser's address bar already matches the access URL the
button targets. This repo's port-forward is a stand-in for that VPN, chosen to
keep the demo's AWS footprint small — see `scripts/lib/port_forward.sh`.

## Cleanup

```bash
# Reset Coder (keeps EKS + RDS running — re-deploy with task coder && task init)
task clean

# Destroy all AWS infrastructure including EKS and RDS
task nuke
```

## Available Commands

| Task | Description |
|------|-------------|
| `task login` | Validate AWS credentials |
| `task up` | Full deploy — `infra` + `coder` + `init` (incl. platform config) in one command |
| `task infra` | Deploy both EKS clusters — platform (RDS, VPC, cluster add-ons) and team (VPC, peering) |
| `task coder` | Deploy Coder Helm release to the platform cluster |
| `task init` | Create Coder admin user + API token, then apply platform config via `coder-config` |
| `task coder-config` | Re-apply Coder platform config (license, provisioner keys) and the team cluster's provisioner — e.g. after rotating `licence.lic` |
| `task clean` | Reset Coder to clean state (keeps both EKS clusters + RDS) |
| `task nuke` | Destroy all AWS infrastructure — both clusters |
| `task status` | Check Coder pod status |
| `task pods` | List pods with node placement |
| `task ports` | Show Coder service and internal NLB hostname |
| `task port-forward` | Forward Coder to localhost:8080 for browser/CLI access |
| `task port-forward-stop` | Stop the persistent port-forward |
| `task nodes` | List the platform cluster's EKS nodes |
| `task team-nodes` | List the team cluster's EKS nodes |
| `task logs` | Stream Coder control plane logs |
| `task info` | Display connection info and credentials |
| `task audit-logs` | Export AI governance audit logs |
| `task ai-logs` | Export AI Bridge interception logs |
| `task connection-logs` | Export Coder connection logs |
| `task upgrade-coder` | Upgrade Coder to the latest (or a specific, `V=x.y.z`) version |
| `task rotate-secret` | Rotate a Secrets Manager secret (`SECRET_NAME=`, `SECRET_VALUE=`) and restart Coder |
| `task validate` | terraform fmt/validate (all `terraform/` dirs) + shellcheck |
| `task help` | List all available tasks |
