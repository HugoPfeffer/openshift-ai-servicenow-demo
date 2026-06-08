# Configuration Guide — IT Self-Service Agent catalog item

The upstream project is configured through `export FOO=...` environment variables
consumed by the `Makefile` (e.g. `make helm-install-prod`). This catalog item
deploys the app through **GitOps** instead, so those same knobs are expressed as
**Helm values** on the ArgoCD Application. This guide maps every knob to *where
you set it here* and *what it maps to in the chart*.

## Where configuration lives (3 layers)

| Layer | File | Holds |
|-------|------|-------|
| **Cluster / infra** | `config.yaml` (standalone) and `common.yaml` (RHDP) | AWS region, node sizes/counts, OpenShift version, which `infra_workloads` (operators) get installed |
| **App config (non-secret)** | `ocp4_workload_gitops_bootstrap_helm_values:` block in `config.yaml` / `common.yaml` | Everything the Makefile would pass as `--set` — model id, eventing mode, replica counts, feature toggles |
| **Secrets** | `secrets.yaml` (real, git-ignored) ← `secrets.example.yaml` (template) | Tokens/passwords, referenced from the helm_values via `{{ ... }}` Jinja |

> The Makefile's `--set` flags were the source of truth for the exact Helm value
> paths below (see `Makefile` `helm_*_args` blocks and `helm/values*.yaml`).

This deployment targets **production mode** (Knative eventing + Kafka) with the
LLM served **in-cluster on a single GPU**, sized for **one concurrent user**.

---

## Configuration map: `make`/`export` var → Helm path → set it here

### LLM (in-cluster GPU serving)

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| `LLM` | `global.models.<LLM>.enabled: true` | helm_values | The `<LLM>` slot name is the YAML key — here `llama-3-1-8b-instruct` |
| `LLM_ID` | `global.models.<LLM>.id` | helm_values | Gated HF repo, `meta-llama/Llama-3.1-8B-Instruct` |
| `LLM_MAX_TOKENS` | `global.models.<LLM>.maxTokens` | helm_values | default `2048` |
| `HF_TOKEN` | `llm-service.secret.hf_token` | **secrets.yaml** (`hf_token`) | REQUIRED for in-cluster model download |
| _(in-cluster on/off)_ | `llm-service.enabled: true` | helm_values | `true` = serve on GPU. `false` = use external endpoint (then set `LLM_URL`/`LLM_API_TOKEN`) |
| `LLM_URL` | `global.models.<LLM>.url` | helm_values | only for EXTERNAL LLM (leave unset here) |
| `LLM_API_TOKEN` | `global.models.<LLM>.apiToken` | helm_values + secrets | only for EXTERNAL LLM |
| `LLM_TOLERATION` | `global.models.<LLM>.tolerations` | helm_values | only needed if the GPU node is tainted (ours is not) |

### Eventing (production vs mock)

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| `KNATIVE_EVENTING` | `requestManagement.knative.eventing.enabled` | helm_values | `true` here (production) |
| `MOCK_EVENTING` | `requestManagement.knative.mockEventing.enabled` | helm_values | `false` here. Chart DEFAULTS to mock — set both explicitly |
| `REPLICA_COUNT` | `requestManagement.kafka.replicas` + `requestManagement.{requestManager,integrationDispatcher,agentService}.replicas` | helm_values | `1` here (single user) |

### Database (pgvector)

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| `POSTGRES_USER` | `pgvector.secret.user` | helm_values | `postgres` |
| `POSTGRES_DBNAME` | `pgvector.secret.dbname` | helm_values | `rag_blueprint` |
| `POSTGRES_PASSWORD` | `pgvector.secret.password` | **secrets.yaml** (`ssa_database_password`) | REQUIRED — generate a strong value |

### ServiceNow

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| _(use mock)_ | `mockServiceNow.enabled: true` | helm_values | default for demos — no real instance needed |
| `SNOW_API_KEY` / `SERVICENOW_API_KEY` | `security.apiKeys.snowIntegration` | secrets.yaml (`servicenow_api_key`) | only for a REAL instance |
| `SERVICENOW_INSTANCE_URL` | `mcp-servers.mcp-servers.self-service-agent-snow.env.SERVICENOW_INSTANCE_URL` | helm_values + secrets | real instance |
| `SERVICENOW_LAPTOP_REFRESH_ID` | `mcp-servers.mcp-servers.self-service-agent-snow.env.SERVICENOW_LAPTOP_REFRESH_ID` | helm_values + secrets | real instance |
| `TEST_USERS` | `mockServiceNow.testUsers` | helm_values | comma-separated test emails |

### Slack

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| `SLACK_BOT_TOKEN` | `security.slack.botToken` | secrets.yaml (`slack_bot_token`) | `xoxb-…` |
| `SLACK_SIGNING_SECRET` | `security.slack.signingSecret` | secrets.yaml (`slack_signing_secret`) | |

### Email

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| _(demo)_ | `security.email.smtpHost/imapHost = test-email-server-*` | helm_values | demo mode auto-deploys Greenmail; hostnames are namespace-dependent |
| `SMTP_HOST`/`SMTP_PORT`/`SMTP_USERNAME`/`SMTP_PASSWORD` | `security.email.smtpHost`/`smtpPort`/`smtpUsername`/`smtpPassword` | secrets.yaml | REAL email only |
| `IMAP_HOST`/`IMAP_PORT` | `security.email.imapHost`/`imapPort` | secrets.yaml | falls back to SMTP creds |

### Safety / PromptGuard

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| `SAFETY` / `SAFETY_ID` | `global.models.<SAFETY>.enabled` / `.id` (+ `.registerShield`) | helm_values | adds Llama-Guard; needs more GPU memory if in-cluster |
| `SAFETY_URL` / `SAFETY_API_TOKEN` | `global.models.<SAFETY>.url` / `.apiToken` | helm_values + secrets | external safety endpoint |
| `PROMPTGUARD_ENABLED` | `promptGuard.enabled` | helm_values | CPU-only model |
| `PROMPTGUARD_MODEL_ID` | `promptGuard.modelId` | helm_values | default `meta-llama/Llama-Prompt-Guard-2-86M` |
| `HF_TOKEN` (promptguard) | `promptGuard.huggingfaceToken` | secrets.yaml (`hf_token`) | reuses the same token |

### Observability

| Make/env var | Helm value path | Set in | Notes |
|---|---|---|---|
| `OTEL_EXPORTER_OTLP_ENDPOINT` | `otelExporter` (+ `llama-stack.otelExporter`) | helm_values + secrets | Jaeger/Tempo/OTel collector URL |
| `ENABLE_LANGFUSE` | `langfuse.enabled` | helm_values | pulls in Redis/ClickHouse/MinIO — heavier; off for ephemeral |
| `LANGFUSE_PUBLIC_KEY`/`LANGFUSE_SECRET_KEY` | `langfuse.config.*` | secrets.yaml | only if Langfuse enabled |

### Cluster / infra (not Helm — set in `config.yaml`/`common.yaml` top level)

| Concept | Variable | Notes |
|---|---|---|
| AWS region | `aws_region` | GPU-instance availability varies by region |
| OpenShift version | `ocp4_installer_version` | ≥ 4.17 for production eventing |
| Control plane | `master_instance_type` / `master_instance_count` | 3 × m6i.2xlarge |
| GPU worker | `worker_instance_type` / `worker_instance_count` | 1 × g6e.4xlarge (hosts everything) |
| Operators installed | `infra_workloads:` list | add/remove operators here |
| App source | `ocp4_workload_gitops_bootstrap_repo_url` / `_repo_revision` / `_repo_path` | the fork + `helm` path |

---

## How to enable an optional integration

1. Put the real value in **`secrets.yaml`** (replace the `<PLACEHOLDER>`).
2. In `config.yaml` / `common.yaml` `helm_values`, set the matching enable flag
   (e.g. `mockServiceNow.enabled: false` + the real ServiceNow env, or add
   `promptGuard.enabled: true`). The Jinja `{{ ... }}` references already wire
   the secret in.
3. Re-sync the ArgoCD Application (or re-run the deploy).

---

## Applying the per-service resource profile (`values-demo.yaml`)

The chart's `helm/values-demo.yaml` carries conservative CPU/memory limits ideal
for ephemeral demos. The `ocp4_workload_gitops_bootstrap` role only supports
**inline** helm values (one dict), not `valueFiles`. Two options:

- **Simplest:** the inline `helm_values` here set the functional config; the
  chart's own `values.yaml` defaults cover the rest. Resource *limits* are
  optional guardrails — fine to omit for a single-user demo.
- **Faithful demo profile:** layer `values-test.yaml` + `values-demo.yaml` by
  editing the role's Application template to add `source.helm.valueFiles`, or
  deploy non-GitOps with `make helm-install-demo NAMESPACE=<ns>`.

---

## Scaling up: Full 70B / production HA

This catalog is sized for one user with an 8B model. To run the documented
**Llama-3.3-70B** and/or a highly-available footprint:

- **GPU node** → change `worker_instance_type` to a 4-GPU node
  (`g5.12xlarge` = 4×A10G 96 GB fits 70B; `g6e.12xlarge` = 4×L40S 192 GB fits
  70B + an in-cluster safety shield), and you likely want a separate tainted GPU
  machineset (`ocp4_workload_machinesets`) plus a dedicated CPU worker.
- **Model** → in `helm_values`, set the `<LLM>` slot to `llama-3-3-70b-instruct-w8a8`
  and `id: meta-llama/Llama-3.3-70B-Instruct` (and tensor-parallel across the GPUs).
- **HA** → raise `requestManagement.kafka.replicas` and the service `replicas`,
  add CPU workers.

---

## Verify before deploying

- **KnativeKafka / Kafka broker class** — production eventing uses a Kafka-backed
  Knative broker. Confirm `ocp4_workload_serverless` (or the demo chart's
  `knative-broker.yaml`) enables the KnativeKafka integration; the chart's
  `kafka-cluster.yaml` creates the Kafka CR (needs the AMQ Streams operator,
  which we install).
- **GPU quota** — request a G/VG On-Demand vCPU quota increase for the chosen GPU
  family in `aws_region` (blank AWS accounts start at 0).
- **`global.models.<LLM>` key name** — must match the model "slot" the chart
  expects; confirm against `helm/values.yaml` `global.models`.
- **`key_name`** — an existing EC2 key pair in `aws_region`.
- **8B vs demo content** — the laptop-refresh prompts were authored against 70B;
  spot-check the conversation quality on 8B and bump the model if needed.

---

## Upstream documentation references

| Topic | File |
|---|---|
| Deploy + env-var setup | `README.md` (Deploy section) |
| Deployment modes (test/prod) | `guides/DEPLOYMENT_MODE_GUIDE.md` |
| All env vars (help) | `Makefile` (help target + `helm_*_args` blocks) |
| Slack | `guides/SLACK_SETUP.md` |
| Email | `guides/EMAIL_SETUP.md` |
| ServiceNow | `guides/SERVICE_NOW_BOOTSTRAP_AUTOMATED.md` |
| Safety shields | `guides/SAFETY_SHIELDS_GUIDE.md` |
| Prompts / max tokens | `guides/PROMPT_CONFIGURATION_GUIDE.md` |
| Performance & scaling | `guides/PERFORMANCE_SCALING_GUIDE.md` |
| Helm value defaults | `helm/values.yaml`, `helm/values-demo.yaml`, `helm/values-production.yaml` |
