When adding packages and tools to the environment, such as apt packages, pip packages, etc., always perform both of the following steps:

1. Update the .devcontainer configuration file to ensure all future builds include the required packages and dependencies.
2. Patch the current live container immediately to resolve the blocking issue without requiring a full environment rebuild.

If the required operation cannot be performed due to insufficient permissions caused by incorrect devcontainer configuration (e.g., missing sudo access or privilege escalation), respond with the exact command that the user must execute manually from the host machine.

When creating new AgnosticV catalog items (common.yaml, dev.yaml, prod.yaml) or standalone config.yaml files, always set the following defaults:

- repo_method: rhn
- update_packages: true
- bastion_instance_image: RHEL94GOLD-latest
- bastion_instance_type: t3a.medium
