# AgnosticD environment — IT Self-Service Agent (Production Mode)

Provisions a **production-grade OpenShift 4 cluster on a blank AWS account**
(the kind handed out by RHDH / Red Hat Demo Platform — *AWS Blank Open
Environment*), pre-loaded with every operator the laptop-refresh demo needs to
run in **Production Mode**, with the **Llama-3.3-70B model served in-cluster on
GPU**.

This covers **infrastructure provisioning only**. The self-service-agent
application (Helm) and the **ServiceNow integration are deployed manually
afterwards** and are intentionally out of scope here.

## Files

| File | Purpose |
|------|---------|
| `it-self-service-agent-prod.yaml` | AgnosticD config vars (the environment definition) |
| `secrets.yaml.example` | Template for credentials — **copy to `secrets.yaml` and fill in** |
| `secrets.yaml` | Your real credentials (git-ignored; never commit) |

## What it builds

| Component | Choice | Why |
|-----------|--------|-----|
| Base config | `ocp4-cluster` (IPI on AWS) | Standard agnosticd OpenShift-on-AWS install |
| OpenShift | 4.18 (≥ 4.17 required) | Demo Production Mode minimum |
| Control plane | 3 × `m6i.2xlarge` | HA |
| CPU workers | 3 × `m6i.4xlarge`, 200 GiB | Base OCP + OpenShift AI + Kafka + Knative + app services |
| GPU pool | 1 × `g6e.12xlarge` (4× L40S, 192 GiB) | Serves Llama-3.3-70B-w8a8 + Llama-Guard-3-8B, tainted `g5-gpu` |
| Operators | OpenShift AI, NVIDIA GPU Operator + NFD, OpenShift Serverless (Knative Eventing), Streams for Apache Kafka + KnativeKafka (broker enabled) | Required by Production Mode |

## Prerequisites

1. A blank AWS account provisioned via **RHDH services** (you get AWS keys + a
   delegated Route53 hosted zone).
2. An [AgnosticD](https://github.com/redhat-cop/agnosticd) checkout.
3. An OpenShift [pull secret](https://console.redhat.com/openshift/install/pull-secret).
4. A **Hugging Face token** with accepted Meta Llama license (gated-model access).
5. **GPU quota**: confirm the account has *Running On-Demand G and VG instances*
   vCPU quota for `g6e.12xlarge` in your region — blank accounts often start at
   0 and need a quota increase. `g6e` is region/AZ-limited; `us-east-2` /
   `us-east-1` are safe defaults.

## Deploy

```bash
# 1. Fill in credentials
cp agnosticd/secrets.yaml.example agnosticd/secrets.yaml
$EDITOR agnosticd/secrets.yaml        # replace every CHANGE_ME

# 2. (recommended) encrypt
ansible-vault encrypt agnosticd/secrets.yaml

# 3. Provision (run from your agnosticd checkout)
ansible-playbook ansible/main.yml \
  -e @<path>/agnosticd/it-self-service-agent-prod.yaml \
  -e @<path>/agnosticd/secrets.yaml \
  -e guid=ssaprod \
  --ask-vault-pass            # if you encrypted secrets
```

Teardown uses the same command with `ansible/destroy.yml`.

## After the cluster is up (manual, not in this config)

1. Serve the model on the GPU pool with the
   [`llm-service`](https://github.com/rh-ai-quickstart/ai-architecture-charts/tree/main/llm-service)
   chart (uses `hf_token`). Tolerate the `g5-gpu` taint.
2. Deploy the app in production mode: `make install INSTALL_MODE=prod NAMESPACE=<ns>`
   (or `make helm-install-prod`).
3. Configure **ServiceNow** per
   [`guides/SERVICE_NOW_BOOTSTRAP_AUTOMATED.md`](../guides/SERVICE_NOW_BOOTSTRAP_AUTOMATED.md).

## Notes & adjustments

- **Cost**: the GPU pool is the dominant cost. `gpu_instance_count` /
  autoscaler vars let it scale to 1; set the autoscaler min to 0 in your
  catalog if you want scale-to-zero between demos.
- **External LLM instead?** Drop the `gpu_*` vars + GPU/NFD/GPU-operator
  workloads, and instead set `LLM_URL` / `LLM_API_TOKEN` at app-deploy time.
- **Role names**: `infra_workloads` entries follow the standard agnosticd
  `ocp4_workloads` catalog. Confirm they exist in your checkout's version and
  reorder only for dependencies (NFD + GPU operator before AI serving).
