# AgnosticD — IT Self-Service Agent (standalone)

All commands run from the AgnosticD checkout root:

```bash
cd ~/work/code/agnosticd
```

ansible-navigator bind-mounts the current directory into the execution
environment automatically; the two `--eev` mounts below expose the catalog
(config + secrets) and the persistent output directory at identical paths
inside the EE.

- Config:  `/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/config.yaml`
- Secrets: `/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/secrets.yaml`
  (provides `guid`, AWS keys, pull secret, RHN creds — no `-e guid=` needed)

## ⚠️ Output directory is provisioning state — never delete it

`output_dir: /workspace/output/{{ guid }}` (e.g. `/workspace/output/ssademo`)
holds the only copy of the state that `destroy.yml` depends on:

| File | Role in destroy |
| --- | --- |
| `ssh_provision_<guid>` | **Critical.** SSH private key for the bastion. If missing, AgnosticD silently generates a *new* key, bastion SSH fails, and `host-ocp4-destroy` (the `openshift-install destroy` that removes the cluster's VPC, EC2 instances, ELBs, and Route53 records) is **skipped without error** — the IPI cluster leaks while only the bastion CloudFormation stack is deleted. |
| `ocp4-cluster_<guid>_kubeconfig`, `_kubeadmin-password` | Cluster access for workload re-runs and debugging. |
| `*_ssh_conf`, `*_ssh_known_hosts`, `ssh-config-*` | Regenerated on every run — not critical. |
| `ocp4-cluster.<guid>.ec2_cloud_template` | Rendered CloudFormation template (provision artifact; destroy locates the stack by tag, not by this file). |

Notes:

- The S3 archive feature (`agnosticd_save_output_dir`) is **not** configured in
  this standalone setup — the local directory is the only copy. Back it up
  (`tar czf ssademo-state.tgz -C /workspace/output ssademo`) before anything
  risky (devcontainer rebuilds keep `/workspace`, but `git clean -xdf` or a
  manual cleanup would destroy it).
- Files are root-owned (written by the EE container). Leave ownership alone;
  the EE reads them fine on subsequent runs.
- The OpenShift installer state itself lives **on the bastion**
  (`openshift-install destroy` runs there) — which is why bastion
  reachability + this SSH key are both hard requirements for a full teardown.

## Provision from scratch

```bash
ansible-navigator run ansible/main.yml \
  --mode stdout \
  --eei quay.io/agnosticd/ee-multicloud:latest \
  --eev /workspace/agnosticv:/workspace/agnosticv \
  --eev /workspace/output/:/workspace/output \
  -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/config.yaml \
  -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/secrets.yaml
```

## Continue a failed provision (no teardown needed)

`main.yml` is re-runnable: the CloudFormation step is idempotent (no-ops if
the stack exists) and workloads converge on re-run.

**Failure before/during the OpenShift install** (no
`ocp4-cluster_<guid>_kubeconfig` in the output dir yet) — re-run the
provision command above unchanged.

**Failure after the cluster is up** (kubeconfig exists / API answers) — skip
the installer and the slow bastion package update:

```bash
ansible-navigator run ansible/main.yml \
  --mode stdout \
  --eei quay.io/agnosticd/ee-multicloud:latest \
  --eev /workspace/agnosticv:/workspace/agnosticv \
  --eev /workspace/output/:/workspace/output \
  -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/config.yaml \
  -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/secrets.yaml \
  -e install_ocp4=false \
  -e update_packages=false
```

- `install_ocp4=false` — gates `host-ocp4-installer`
  (`software_playbooks/openshift4.yml`). Only set it once the install
  actually completed; re-running a half-finished IPI install needs the full
  command instead.
- `update_packages=false` — skips the bastion `dnf update` on re-runs.
- Do **not** pass `stack_deployed=true` — nothing in the current AgnosticD
  checkout consumes that variable (CloudFormation idempotency makes it
  unnecessary).

Quick check for which case you're in:

```bash
ls /workspace/output/ssademo/ocp4-cluster_ssademo_kubeconfig 2>/dev/null \
  && echo "cluster installed -> use install_ocp4=false" \
  || echo "no cluster yet -> plain re-run"
```

## Destroy the entire environment

```bash
ansible-navigator run ansible/destroy.yml \
  --mode stdout \
  --eei quay.io/agnosticd/ee-multicloud:latest \
  --eev /workspace/agnosticv:/workspace/agnosticv \
  --eev /workspace/output/:/workspace/output \
  -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/config.yaml \
  -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/secrets.yaml
```

Destroy sequence (from `configs/ocp4-cluster/destroy_env_ec2.yml`): start any
stopped EC2 instances → run `remove_workloads` → SSH to the bastion and run
`openshift-install destroy` (removes the IPI cluster) → delete the bastion
CloudFormation stack.

**Verify the teardown actually completed** — the bastion wait is
`ignore_errors: true` and the cluster-destroy step is silently skipped when
the bastion is unreachable:

1. In the destroy output, confirm the play *"Have the OpenShift installer
   cleanup what it did"* ran `host-ocp4-destroy` (it must not be skipped).
2. Afterwards, confirm nothing tagged for the environment remains:

   ```bash
   aws ec2 describe-instances --region us-east-2 \
     --filters "Name=tag:guid,Values=ssademo" \
       "Name=instance-state-name,Values=running,stopped,pending" \
     --query "Reservations[].Instances[].InstanceId" --output text
   aws cloudformation describe-stacks --region us-east-2 \
     --query "Stacks[?contains(StackName, 'ssademo')].StackName" --output text
   ```

   Both should return nothing. If instances remain, the IPI destroy was
   skipped — re-run destroy with the output dir (SSH key) intact, or run
   `openshift-install destroy cluster` manually from the bastion before it
   is gone.

Only delete `/workspace/output/<guid>` after a verified destroy.
