ansible-navigator run ansible/main.yml \
 --mode stdout \
 --eei quay.io/agnosticd/ee-multicloud:latest \
 --eev /workspace/agnosticv:/workspace/agnosticv \
 --eev /workspace/output/:/workspace/output \
 -e @/workspace/agnosticv/config.yaml \
 -e @/workspace/agnosticv/secrets.yaml
