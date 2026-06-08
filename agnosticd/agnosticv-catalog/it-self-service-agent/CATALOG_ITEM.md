# Catalog Item: IT Self-Service Agent (Laptop Refresh) on OpenShift AI

Provisions a compact, GPU-enabled OpenShift 4 cluster **on AWS** and deploys the
`it-self-service-agent` laptop-refresh demo from a personal fork **via GitOps**
(OpenShift GitOps / ArgoCD). Classic AgnosticD (`env_type: ocp4-cluster`,
`cloud_provider: ec2`). Runs the full **production** architecture sized for a
**single demo user** (ephemeral — conferences, throwaway environments).

| File | Purpose |
|------|---------|
| `common.yaml` | AgnosticV/RHDP catalog form — deploy vars **+** Babylon `__meta__` |
| `dev.yaml` | Development overlay (`purpose: development`) |
| `config.yaml` | **Standalone** AgnosticD config — same vars, Babylon/metadata stripped |
| `secrets.example.yaml` | Documented secrets template — copy to `secrets.yaml` |
| `secrets.yaml` | Sample secrets (fake values; git-ignored — never commit real creds) |
| `CONFIGURATION.md` | **Every `make`/`export` knob → Helm path → which file to set it in** |
| `description.adoc` | RHDP catalog listing text |
| `CATALOG_ITEM.md` | This file — design notes + **Missing Credentials** |

## Design (single-user, ephemeral, production mode)

- **Topology — 4 nodes:** 3 × `m6i.2xlarge` control-plane + **1 GPU worker**
  (`g6e.4xlarge` = 16 vCPU / 128 GiB / 1×L40S 48 GB). The GPU worker is
  **untainted** and hosts *everything* — operators, app, and the model — so node
  count (and cost) stays minimal. The 8B model claims the GPU via a
  `nvidia.com/gpu` request. (`g5.4xlarge` / A10G is the cheaper alternative.)
- **LLM:** Llama-3.1-8B-Instruct served **in-cluster** on the single GPU via the
  chart's `llm-service` subchart (`llm-service.enabled: true`). A single 48 GB
  GPU serves an 8B model comfortably — avoids a 4-GPU node. Needs `HF_TOKEN`.
- **Mode:** PRODUCTION event-driven — Knative Eventing + Kafka (single broker).
- **Operators:** OpenShift AI (RHOAI), NVIDIA GPU + NFD, Serverless, AMQ Streams,
  OpenShift GitOps. (No `ocp4_workload_machinesets` — the single default worker
  *is* the GPU node; NFD + the GPU operator label/enable it in place.)
- **ServiceNow:** bundled mock; **email:** bundled test server. Real integrations
  are optional — see `CONFIGURATION.md`.

GitOps source: `https://github.com/HugoPfeffer/openshift-ai-servicenow-demo.git`
@ `main`, path `helm`. Helm values use the chart's **real** value paths
(`global.models.*`, `llm-service.*`, `requestManagement.knative.*`,
`pgvector.secret.*`, `security.*`) — verified against the Makefile `helm_*_args`
and `helm/values*.yaml`.

## Two ways to deploy

**Standalone (no Babylon):**
```bash
cd ~/work/code/agnosticd
ansible-playbook ansible/main.yml -e @config.yaml -e @secrets.yaml -e guid=ssademo
ansible-playbook ansible/destroy.yml -e @config.yaml -e @secrets.yaml -e guid=ssademo
```

**Via RHDP/Babylon:** `common.yaml` + `dev.yaml` are the catalog item.

## Configuration

All the upstream `export FOO=...` / `make` knobs and where to set them here are
documented in **`CONFIGURATION.md`** (env var → Helm value path → file). It also
covers enabling optional integrations and scaling up to the full 70B / HA.

## Items to verify before deploying (see CONFIGURATION.md "Verify")

- KnativeKafka / Kafka broker class enabled for production eventing
- GPU vCPU quota for the chosen GPU family in `aws_region`
- `global.models.<LLM>` slot name matches the chart
- `key_name` is an existing EC2 key pair
- 8B conversation quality vs the 70B-authored prompts (bump model if needed)

---

# Missing Credentials

Not covered by the available credentials (AWS IAM creds + Red Hat account +
pull secret). Each is a `<PLACEHOLDER>` in `secrets.example.yaml` / `secrets.yaml`
and is wired into the GitOps Helm values via Jinja. The core demo needs only
`HF_TOKEN` and a generated `DATABASE_PASSWORD`; everything else is optional.

| Placeholder | Required? | What it's for | How / where to obtain |
|-------------|-----------|---------------|------------------------|
| `<HF_TOKEN>` | **Required** | Pull gated **Llama-3.1-8B-Instruct** for in-cluster GPU serving | https://huggingface.co/settings/tokens — account must have accepted the Meta Llama license |
| `<DATABASE_PASSWORD>` | **Required** | pgvector/PostgreSQL password (`pgvector.secret.password`) | Generate a strong secret; don't keep the chart default |
| `AWS_SESSION_TOKEN` | **Required if STS** | Temporary-credential session token | Same STS issuance as your key; **export in shell** (agnosticd can't template it) |
| `<SERVICENOW_INSTANCE_URL>` | Optional | Real ServiceNow instead of mock | Your instance / free PDI at developer.servicenow.com |
| `<SERVICENOW_API_KEY>` | Optional | MCP server service-account auth | ServiceNow → System OAuth / API Access |
| `<SERVICENOW_LAPTOP_REFRESH_ID>` | Optional | Catalog item sys_id for laptop refresh | ServiceNow → Service Catalog → item sys_id |
| `<SLACK_BOT_TOKEN>` | Optional | Slack channel | Slack app → OAuth & Permissions (`xoxb-…`) |
| `<SLACK_SIGNING_SECRET>` | Optional | Verify Slack signatures | Slack app → Basic Information |
| `<SMTP_HOST>` / `<SMTP_USERNAME>` / `<SMTP_PASSWORD>` | Optional | Real outbound email (demo uses Greenmail) | Your mail provider (Gmail: App Password) |
| `<IMAP_HOST>` | Optional | Real inbound email | Your mail provider; falls back to SMTP creds |
| `<LANGFUSE_PUBLIC_KEY>` / `<LANGFUSE_SECRET_KEY>` | Optional | Session-level LLM observability | Langfuse project → Settings → API Keys |
| `<OTEL_EXPORTER_OTLP_ENDPOINT>` | Optional | Distributed tracing collector | URL of a Jaeger/Tempo/OTel collector you deploy |

## Covered (no placeholder needed)

- **AWS access key + secret** → `aws_access_key_id` / `aws_secret_access_key`.
- **OpenShift pull secret** → `ocp4_pull_secret` (or `/includes/secrets/ocp4_token.yaml`).
- **Cluster admin password** → auto-generated by `ocp4_workload_authentication`.
- **External LLM URL / token** → not used; the 8B model is served in-cluster on GPU.
