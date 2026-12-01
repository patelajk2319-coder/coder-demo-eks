# CLAUDE.md — Project Standards

## Scope
This repo owns the platform layer: EKS, RDS PostgreSQL, Secrets Manager, the Coder
server — plus a second, peered team EKS cluster (`terraform/cluster/team`) and its
external Coder provisioner (`terraform/cluster/team-provisioner`), both previously a
separate repo (`coder-team-cluster-demo`, now archived) and folded in here so the
whole stack deploys from one place. It never defines `coder_agent`/`coder_app`/
templates or creates workspaces — that belongs in a separate workspaces/templates
repo. RBAC granted here (e.g. the workspace-provisioner ClusterRole, on both
clusters) is the platform's job since it's a cluster security boundary, but *what*
gets provisioned with it is not.

Node-pool scheduling follows the same split: this repo owns the `coder.com/node-pool`
node labels and taints on both clusters, each pool labeled *and* tainted so nothing
lands on it without an explicit nodeSelector + toleration. The platform cluster has
two pools — `coderd` (the Coder server only, isolated from everything else per
https://coder.com/docs/admin/infrastructure/validated-architectures taken a step
further) and `system` (ALB controller, EBS CSI controller, Secrets Store CSI driver,
CoreDNS). The team cluster has three — `system` (its own CoreDNS/EBS CSI), `provisioner`
(the external Coder provisioner daemon only), and `workspaces` (actual workspace
pods — template repos such as coder-template-api-python schedule onto this one via
a matching `nodeSelector`/`tolerations`). Per-node DaemonSets that must run
everywhere regardless of pool (vpc-cni, kube-proxy, the EBS CSI node plugin) are
untouched on both clusters — they tolerate all taints by default.

## Language
US English throughout all documentation, comments, and output strings.

## Shell Scripts
- Strict mode in every script: `set -euo pipefail`
- Source `scripts/lib/colors.sh` for all output (never raw `echo` with colour codes)
- Source `scripts/lib/cluster_context.sh` before any `kubectl` or `helm` invocation
- All scripts must be idempotent — safe to re-run without side effects
- Validate required environment variables at the top of each script using `: "${VAR:?message}"`

## Terraform
- Official providers only — never community forks (`hashicorp/aws`, `hashicorp/kubernetes`, `hashicorp/helm`, `hashicorp/tls`, `coder/coderd`)
- Version constraints: `~>` for providers, `>= 1.5.7` for Terraform itself
- Registry modules: prefer `terraform-aws-modules/*` (the canonical AWS community org — unverified, but official-providers-only under the hood, pinned with `~>`) and `aws-ia/*` (AWS's own GitHub org) over hand-rolled resources for generic infrastructure (VPC, EKS, IAM-for-IRSA). Write custom resources only for what's genuinely project-specific (RDS stays hand-rolled here — nothing in this repo uses the parameter-group/replica/Blue-Green surface a module would add). Don't adopt a module that forces a provider major-version bump for a marginal line-count win (this is why `aws-ia/eks-blueprints-addons` was rejected — it needs `hashicorp/helm ~> 3.0`).
- No heredocs for Kubernetes manifests — use `yamlencode()`
- One module per logical concern; no monolithic main.tf files
- All sensitive outputs marked `sensitive = true`
- IAM roles follow least privilege — scope policies to specific resource ARNs, not `*`, wherever the AWS API allows it
- Prefer Terraform over scripts/CLI: build logic (connection strings, derived values) in HCL, not bash string interpolation
- Bridge the six separate `terraform/` states (`core-infra`, `addons`, `coder`, `coderd`, `cluster/team`, `cluster/team-provisioner`) with `terraform_remote_state`, not scripts extracting `terraform output` into `-var` flags
- No variables for values that are never actually going to vary (e.g. each cluster's region is a hardcoded literal, not a variable — `eu-west-1` for the platform, `eu-west-2` for the team cluster, deliberately different so they need real VPC peering) — IaC should be explicit, not configurable by default

## Helm
- Official charts only, pinned to explicit versions — never `latest`
- All values externalised to `helm-chart/coder-stack/values/<component>/<component>.yaml`
- No inline `--set` flags in scripts for non-trivial values

## Taskfile
- Tasks must have a `desc:` field
- Tasks that call scripts pass through `.env` via the `dotenv` directive at file root
- Deployment order: `login` → `infra` → `coder` → `init`
- Cleanup order: `clean` (keep EKS running) or `nuke` (destroy everything, both
  clusters — it tears down the team cluster's provisioner and EKS cluster before
  the platform's VPC, since the peering connection would otherwise block that
  VPC's teardown)

## Deployment Workflow
Strict ordering must be followed:
1. `task login` — validate AWS credentials
2. `task infra` — deploy the platform cluster (EKS + RDS PostgreSQL + cluster
   add-ons) and the team cluster (EKS + VPC peering back to the platform) via
   Terraform. The team cluster's own VPC/EKS only need the platform's VPC
   (already up), so this is safe before Coder exists; its *provisioner* isn't
   deployed yet — see step 4.
3. `task coder` — deploy Coder to the platform cluster via Terraform (Helm release)
4. `task init`  — create admin user + mint an API token, then apply platform config
   (license, provisioner keys) via the coderd Terraform provider, and deploy the
   team cluster's external provisioner with that freshly-minted key. Bootstrap
   (imperative) and platform config (declarative) can't be a single Terraform
   apply — the coderd provider needs the token to configure itself. The team
   provisioner has to wait for this step, not step 2, because it needs both the
   provisioner key (minted here) and Coder's own Load Balancer (created in step 3)
   — its security-group rule would otherwise fail with "no matching EC2 Security
   Group found" on a from-scratch deploy. `task coder-config` re-runs just the
   second half (platform config + team provisioner), standalone.

## Governance Notes (for interview context)
- LLM API keys are stored in AWS Secrets Manager, read into the `coder` namespace
  only via the Secrets Store CSI Driver
- They are never injected into workspace pod specs
- Workspace pods run in isolated namespaces: `coder-ws-<owner>-<workspace>`
- NetworkPolicy restricts workspace egress to an explicit allowlist

## Network Exposure
- Coder's service LoadBalancer is internal-only (VPC-private, via the AWS Load
  Balancer Controller) — never expose it publicly
- Access from outside the VPC goes through `task port-forward` / `scripts/lib/port_forward.sh`
- `CODER_ACCESS_URL` is the internal NLB hostname, advertised to workspace agents
  — scripts outside the cluster must use the local port-forward, not this URL directly
- The EKS API server itself stays public so `kubectl`/`helm`/Terraform work from the deploy machine; cluster access is IAM-native (EKS Access Entries), not the legacy aws-auth ConfigMap
