ansible-navigator run ansible/main.yml \
 --mode stdout \
 --eei quay.io/agnosticd/ee-multicloud:latest \
 --eev /workspace/agnosticv:/workspace/agnosticv \
 --eev /workspace/output/:/workspace/output \
 -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/config.yaml \
 -e @/workspace/agnosticv/agnosticv-catalog/it-self-service-agent/secrets.yaml
