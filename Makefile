# Optional: loads .env before Ansible (AWS keys, profile, etc.). See scripts/with-env.sh.
.PHONY: collections tier0 tier0-check

collections:
	ansible-galaxy collection install -r requirements.yml

tier0:
	./scripts/with-env.sh ansible-playbook playbooks/tier0.yml

tier0-check:
	./scripts/with-env.sh ansible-playbook playbooks/tier0.yml --check
