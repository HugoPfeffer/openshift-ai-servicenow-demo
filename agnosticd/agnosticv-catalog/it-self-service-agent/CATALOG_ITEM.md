# Catalog Item: IT Self-Service Agent (Laptop Refresh) on OpenShift AI

Provisions a GPU-enabled OpenShift 4 cluster **on AWS** and deploys the
`it-self-service-agent` laptop-refresh demo from a personal fork **via GitOps**
(OpenShift GitOps / ArgoCD). Classic AgnosticD (`env_type: ocp4-cluster`,
`cloud_provider: ec2`).

| File | Purpose |
|------|---------|
| `common.yaml` | AgnosticV/RHDP catalog form — deploy vars **+** Babylon `__meta__` |
| `dev.yaml` | Development overlay (`purpose: development`) |
| `config.yaml` | **Standalone** AgnosticD config — same vars, Babylon/metadata stripped |
| `secrets.example.yaml` | Documented secrets template — copy to `secrets.yaml` |
| `secrets.yaml` | Sample secrets (fake values; git-ignored — never commit real creds) |
| `description.adoc` | RHDP catalog listing text |
| `CATALOG_ITEM.md` | This file — design notes + **Missing Credentials** |

## Two ways to deploy

**Standalone (no Babylon)** — feed `config.yaml` straight to an AgnosticD checkout:

```bash
cd ~/work/code/agnosticd
ansible-playbook ansible/main.yml -e @config.yaml -e @secrets.yaml -e guid=ssaprod
# teardown:
ansible-playbook ansible/destroy.yml -e @config.yaml -e @secrets.yaml -e guid=ssaprod
```

**Via RHDP/Babylon** — `common.yaml` + `dev.yaml` are the catalog item.

## What it builds (inferred from README.md)

GPU OpenShift 4.18 on AWS (3× `m6i.2xlarge` masters, 3× `m6i.4xlarge` workers) with:

- **GPU pool** — `ocp4_workload_machinesets` group: 1×`g6e.12xlarge` (4×L40S, 192 GiB), tainted `g5-gpu`, serving **Llama-3.3-70B-w8a8** in-cluster
- **GPU enablement** — `ocp4_workload_nvidia_gpu_setup` (NFD + NVIDIA GPU operator)
- **OpenShift AI** — `ocp4_workload_rhods_olm`
- **Event backbone operators** — `ocp4_workload_serverless` (Knative) + `ocp4_workload_amq_streams` (Kafka). The demo's **own Helm chart** creates the Kafka cluster CR and Knative broker/triggers (`helm/templates/kafka-cluster.yaml`, `knative-broker.yaml`), so only the operators are needed here.
- **GitOps** — `ocp4_workload_openshift_gitops` (ArgoCD operator) then `ocp4_workload_gitops_bootstrap` syncs the fork's `helm/` chart in **production mode**

GitOps source: `https://github.com/HugoPfeffer/openshift-ai-servicenow-demo.git` @ `main`, path `helm`.

## GitOps role — resolved

The "source field content through GitOps" role was identified in the AgnosticD
checkout (`~/work/code/agnosticd`) as **`ocp4_workload_gitops_bootstrap`**
(creates an ArgoCD Application from `*_repo_url` / `*_repo_revision` /
`*_repo_path` with `*_helm_values`), preceded by **`ocp4_workload_openshift_gitops`**
(installs the ArgoCD operator). No placeholder needed.

## Items still to verify before deploying

- **`ocp4_workload_gitops_bootstrap_helm_values` keys** — mirror
  `helm/values-production.yaml`; confirm exact value names against the chart
  (a single ArgoCD Application renders `helm/` directly with these overrides).
- **AWS STS session token** — classic AgnosticD does **not** template a session
  token. If your AWS creds are temporary (you have `AWS_SESSION_TOKEN`), export
  all three (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`)
  in the shell before running `ansible-playbook`. See `secrets.example.yaml`.
- **GPU quota** — request a G/VG On-Demand vCPU quota increase for `g6e` in
  `us-east-1`/`us-east-2` (blank accounts often start at 0).
- **`key_name`** — must reference an existing EC2 key pair in `aws_region`.
- **Operator channels** — `nvidia_gpu_operator_channel: v23.6` and
  `ocp4_workload_rhods_olm` channel are role-default-ish; bump to current GA.
- **EE image / scm_ref** — confirm `quay.io/agnosticd/ee-multicloud` tag and the
  agnosticd `scm_ref` your environment uses.

---

# Missing Credentials

Not covered by the available credentials (AWS IAM creds + Red Hat account +
pull secret). Each is a `<PLACEHOLDER>` in `secrets.example.yaml` / `secrets.yaml`
and is wired into the GitOps Helm values. The core demo needs only `HF_TOKEN`
and a generated `DATABASE_PASSWORD`; everything else is optional.

| Placeholder | Required? | What it's for | How / where to obtain |
|-------------|-----------|---------------|------------------------|
| `<HF_TOKEN>` | **Required** (core) | Pull gated **Llama-3.3-70B-w8a8** (and Llama-Guard-3-8B) for in-cluster serving | https://huggingface.co/settings/tokens — account must have accepted the Meta Llama license |
| `<DATABASE_PASSWORD>` | **Required** (core) | pgvector/PostgreSQL password (conversation state + RAG store) | Generate a strong secret; don't keep the chart default `rag_password` |
| `AWS_SESSION_TOKEN` | **Required if STS** | Temporary-credential session token for AWS | From the same STS issuance as your access key; **export in shell** (agnosticd can't template it) |
| `<SERVICENOW_INSTANCE_URL>` | Optional | Real ServiceNow instead of bundled mock | Your instance / free PDI at developer.servicenow.com |
| `<SERVICENOW_API_KEY>` | Optional | MCP server service-account auth | ServiceNow → System OAuth / API Access → API key |
| `<SERVICENOW_LAPTOP_REFRESH_ID>` | Optional | Catalog item sys_id for laptop refresh | ServiceNow → Service Catalog → item `sys_id` |
| `<SLACK_BOT_TOKEN>` | Optional | Slack conversational channel | Slack app → OAuth & Permissions → Bot token (`xoxb-…`) |
| `<SLACK_SIGNING_SECRET>` | Optional | Verify Slack request signatures | Slack app → Basic Information → Signing Secret |
| `<SMTP_HOST>` / `<SMTP_USERNAME>` / `<SMTP_PASSWORD>` | Optional | Outbound email notifications | Your mail provider (Gmail: App Password) |
| `<IMAP_HOST>` | Optional | Inbound email intake | Your mail provider; falls back to SMTP creds |
| `<LANGFUSE_PUBLIC_KEY>` / `<LANGFUSE_SECRET_KEY>` | Optional | Session-level LLM observability | Langfuse project → Settings → API Keys |
| `<OTEL_EXPORTER_OTLP_ENDPOINT>` | Optional | Distributed tracing collector | URL of a Jaeger/Tempo/OTel collector you deploy |

## Covered (no placeholder needed)

- **AWS access key + secret** → `aws_access_key_id` / `aws_secret_access_key` in `secrets.yaml`.
- **OpenShift pull secret** → `ocp4_pull_secret` (`secrets.yaml`, or `/includes/secrets/ocp4_token.yaml` in RHDP form).
- **Cluster admin password** → auto-generated by `ocp4_workload_authentication` (or set explicitly in `secrets.yaml`).
- **External LLM URL / token** → not needed; model served in-cluster on GPU.
