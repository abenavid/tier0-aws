# Tier 0 AWS (Ansible scaffold)

Minimal [Ansible](https://docs.ansible.com/) layout for **Tier 0** AWS: account-level foundation and shared networking primitives (VPC, baseline IAM placeholders, optional logging/KMS/S3, **optional gated EC2 VMs**). The playbook also encodes a **disaster recovery dependency stack** (bottom to top): each layer must be in a good state before the next tier can be recovered reliably. It does **not** ship full application patterns out of the box (no ECS/EKS, full RDS/Exchange/Citrix automation, ACM issuance, or Route53 association)—those slots are **stubs or templates** for you to implement.

## Disaster recovery process

**Principle.** Recovery is ordered like a stack: network and connectivity first, then storage and audit surfaces, then identity and shared services, then data platforms, then user access, then business applications, and finally automated checks that the stack is usable. If you bring up databases before DNS or VPC routes exist, cutover will fail or behave unpredictably; the role order in `playbooks/tier0.yml` reflects that dependency chain.

**How automation fits.** [Ansible](https://docs.ansible.com/) runs on your controller against AWS APIs (`connection: local`). The role `orchestration_dotenv` optionally loads a repo-root `.env` into the play environment so the same runbooks work with your usual credential pattern; otherwise use `AWS_PROFILE` / standard SDK variables. That is the “automation and orchestration” side of the diagram: one ordered workflow instead of ad hoc console steps.

**Layers in this repository.**

| Order | Layer (concept) | What runs here |
|------:|-----------------|----------------|
| — | Automation | `orchestration_dotenv` (always, via `tags: [always]`) |
| 1 | Network foundation | `networking_vpc`, `networking_security_groups`, `networking_vpc_endpoints`, plus **stubs** `networking_vpn`, `networking_load_balancers` |
| 2 | Storage & backup / audit | `storage_kms`, `storage_s3`, **stubs** `storage_backup`, `storage_nas_files`, `compliance_cloudtrail`, `compliance_config` |
| 3 | Identity & core infra | `identity_iam`, **stubs** `identity_directory`, `identity_dns`, `identity_ntp`, `identity_pki`, `identity_radius`, `identity_security_services` (GuardDuty/Hub/Inspector reminders only) |
| 4 | Database & data services | **Stub** `database_relational` (RDS / SQL Server / Oracle / Exadata-shaped extension point) |
| 5 | User access & remote | `access_ec2_vms`, **stub** `access_citrix_vdi` |
| 6 | Business applications | **Stubs** `applications_exchange`, `applications_file_services`, `applications_line_of_business` |
| 7 | Recovery validation | `validation_recovery` (API checks when `tier0_dr_validation_enabled=true`) |

**Implemented vs stub.** Roles that create real AWS resources when you flip the right `tier0_*` variables are documented under [Safe default behavior](#safe-default-behavior) and [Phase 2 variables](#phase-2-variables-flip-when-ready). **Stub** roles default to doing nothing visible; if you set their `tier0_*_enabled` flag to `true`, they print a short **debug** message pointing at `templates/dr_extension_vars.yml.j2` or `templates/extra_vars.example.yml.j2` inside that role. Copy those outlines into `group_vars`, vault, or an extra-vars file and replace them with real tasks when you are ready—there is no second magic step.

**Typical workflow.**

1. **Prepare the controller:** Python venv with `boto3` / `botocore`, `ansible-galaxy collection install -r requirements.yml`, and inventory under `inventory/`.
2. **Set context:** Edit `inventory/group_vars/all.yml` (region, CIDRs, gates). Keep secrets in vault or `.env` (not committed).
3. **Dry run:** `ansible-playbook playbooks/tier0.yml --check` (or `make tier0-check` if you use the Makefile wrapper).
4. **Apply:** Run the same without `--check` when satisfied. Use **`--tags`** to limit scope (for example `vpc` first, then `endpoints`), or **`--tags dr_layer_1_network`** through **`dr_layer_7_validation`** to align with recovery phases.
5. **Validate:** After lower layers have run at least once, enable `tier0_dr_validation_enabled` and include `dr_layer_7_validation` (or run the full play) so Layer 7 can assert VPC (and optional SG) presence in the API.

**Facts between roles.** Some roles depend on variables set earlier in the play (for example `tier0_vpc_id` from `networking_vpc`). If you use tags, run prerequisite tags first or run the full playbook—see the notes under [Tags](#tags).

## Layout

Roles under `roles/` are named `<layer>_<service>` (for example `networking_vpc`, `storage_s3`, `validation_recovery`). Stub roles mirror gaps in the DR diagram (VPN, load balancers, backup, NAS, AD/DNS/NTP/PKI/RADIUS, databases, Citrix/VDI, Exchange, file services, line-of-business): each has `defaults/main.yml` with a `tier0_*_enabled` flag (default `false`) and `templates/*.j2` outlines—no cloud resources unless you extend the role.

```text
ansible.cfg
Makefile
scripts/with-env.sh
requirements.yml
inventory/hosts.ini
inventory/group_vars/all.yml
inventory/group_vars/vault.yml.example
playbooks/tier0.yml
roles/
  orchestration_dotenv/
  networking_vpc/ networking_security_groups/ networking_vpc_endpoints/ networking_vpn/ networking_load_balancers/
  storage_kms/ storage_s3/ storage_backup/ storage_nas_files/
  compliance_cloudtrail/ compliance_config/
  identity_iam/ identity_directory/ identity_dns/ identity_ntp/ identity_pki/ identity_radius/ identity_security_services/
  database_relational/
  access_ec2_vms/ access_citrix_vdi/
  applications_exchange/ applications_file_services/ applications_line_of_business/
  validation_recovery/
examples/tier0-extra-vars-all-gates-false.yml
```

## Prerequisites

- Ansible **2.15+** (ansible-core with collections support).
- Python **3.9+** on the controller.
- `boto3` / `botocore` in a **project virtualenv** (Homebrew Python is PEP 668 and blocks system-wide `pip install`). `inventory/group_vars/all.yml` sets `ansible_python_interpreter` to `.venv/bin/python`. One-time setup from the repo root:
  ```bash
  python3 -m venv .venv
  .venv/bin/pip install boto3 botocore packaging
  ```
  (`packaging` silences an optional version-check warning from the AWS collections.)

## Install collections

Pinned versions live in `requirements.yml` (`amazon.aws`, `community.aws`).

```bash
ansible-galaxy collection install -r requirements.yml
```

## AWS credentials

Use the standard AWS SDK chain (environment variables, `~/.aws/credentials`, or instance role). Ansible does **not** read `.env` files by itself; boto3 only sees variables in the shell environment.

**Optional — load a repo-root `.env` before Ansible:** keep secrets out of git (`.env` is gitignored) and run via the wrapper or Make:

```bash
chmod +x scripts/with-env.sh   # once
./scripts/with-env.sh ansible-playbook playbooks/tier0.yml --check
# or
make tier0-check
```

Without `.env`, use profiles or exports as usual:

```bash
export AWS_PROFILE=your-dev-profile
export AWS_REGION=us-east-1   # optional if tier0_aws_region is set
ansible-playbook playbooks/tier0.yml --check
```

The play targets `localhost` with `connection: local`; the **AWS region** comes from `tier0_aws_region` in `inventory/group_vars/all.yml` (and `module_defaults` in the playbook).

## Safe default behavior

With defaults, the main playbook creates **only**:

- A VPC with public + private subnets across up to three AZs, an Internet Gateway, and route tables (private subnets have **no** default route to a NAT gateway unless you enable NAT).
- An IAM **group** placeholder (`tier0-operators-readonly`) with **no** attached managed policies until you add ARNs.
- A **placeholder security group** with **no ingress**; egress allows all destinations (see security note below).

Everything “expensive” or security-product-related is behind booleans defaulting to **`false`**: NAT, **EC2 VMs**, S3 bucket, KMS CMK, CloudTrail, AWS Config, VPC gateway endpoints, GuardDuty, Security Hub, Inspector.

## Tags

| Tag            | Roles / scope                                      |
|----------------|----------------------------------------------------|
| `vpc`          | `networking_vpc`, `networking_security_groups`, `networking_vpc_endpoints` |
| `vms`, `ec2`, `compute` | `access_ec2_vms` (requires VPC + placeholder SG facts) |
| `iam`          | `identity_iam`                                    |
| `logging`      | `storage_s3`, `compliance_cloudtrail`, `compliance_config` |
| `endpoints`    | `networking_vpc_endpoints`                        |
| `s3`, `kms`, `cloudtrail`, `config`, `security`, … | Finer-grained tags on roles (see `playbooks/tier0.yml`) |
| `dr_layer_*`   | Layer tags (`dr_layer_1_network` … `dr_layer_7_validation`) for recovery ordering |

Examples:

```bash
ansible-playbook playbooks/tier0.yml --tags vpc,iam
ansible-playbook playbooks/tier0.yml --tags endpoints
ansible-playbook playbooks/tier0.yml --tags vpc,security_groups,vms
```

**Note:** `--tags endpoints` or `--tags security_groups` requires VPC facts (`tier0_vpc_id`, `tier0_private_route_table_id`). Run `--tags vpc` first or use the full play.

**VMs:** `--tags vms` needs `tier0_ec2_enabled=true`, a non-empty `tier0_ec2_vms` list, and facts from **`vpc` + `security_groups`** (`tier0_public_subnet_ids`, `tier0_private_subnet_ids`, `tier0_placeholder_internal_sg_id`). Example: `--tags vpc,security_groups,vms`.

## Phase 2 variables (flip when ready)

| Variable | Effect |
|----------|--------|
| `tier0_nat_enabled` | Adds EIP + NAT Gateway in the first public subnet; private route table gets `0.0.0.0/0` → NAT. |
| `tier0_s3_log_bucket_enabled` + `tier0_s3_bucket_name` | Creates an S3 bucket with **block public access**; optional `tier0_s3_versioning`, `tier0_s3_encryption`, `tier0_s3_attach_policy_template`. |
| `tier0_kms_cmk_enabled` | Creates a CMK; `tier0_kms_enable_key_rotation` (default `false`) controls rotation. |
| `tier0_cloudtrail_enabled` + `tier0_cloudtrail_s3_bucket` | Creates a trail via `amazon.aws.cloudtrail`. You must still apply AWS’s **CloudTrail bucket policy** to the target bucket (not included here). |
| `tier0_config_enabled` + `tier0_config_s3_bucket` | Creates Config IAM role, recorder, and delivery channel. Extend **S3 bucket policy** for Config and complete recorder startup per AWS docs. |
| `tier0_endpoints_enabled` | Master switch; set `tier0_vpc_endpoint_s3_gateway` / `tier0_vpc_endpoint_dynamodb_gateway` to create gateway endpoints. |
| `tier0_ec2_enabled` + `tier0_ec2_vms` | Launches **EC2** instances (`name`, `instance_type`, `subnet_id` or `subnet_placement`). **OS:** set `os: rhel` or `os: windows` and omit `ami` to pick the **latest** matching image via `ec2_ami_info` (RHEL: Red Hat owner `309956199498`, name glob `RHEL-<major>*x86_64*` or `*aarch64*` when `architecture: arm64`; Windows: owner `amazon`, `Windows_Server-<ver>-English-Full-Base-*`). Or set **`ami`** explicitly; if you omit `os`, it defaults to **rhel** for lookup/tags/wait. Optional: `key_name`, `assign_public_ip`, `security_groups`, `user_data` (use **vault** for secrets), `imdsv2_required`, `rhel_major_version`, `windows_server_version`, `wait_timeout`. |
| `tier0_ec2_default_to_placeholder_sg` | When `true` (default), attach the Tier 0 placeholder SG unless a VM sets `security_groups`. |
| `tier0_ec2_imdsv2_required` | When `true`, new instances get IMDSv2-only metadata unless a VM overrides with `imdsv2_required`. |
| `tier0_iam_operator_groups[].managed_policy_arns` | Attach read-only or operator AWS managed policy ARNs. |
| `tier0_oidc_provider_*` + `tier0_oidc_provider_enabled` | **Stub only** in pinned collections: no OIDC provider resource is created; use Console/TF/CFN or extend the playbooks. |

`examples/tier0-extra-vars-all-gates-false.yml` lists the gate variables explicitly set to false for copy/paste clarity. DR **stub** toggles (`tier0_networking_vpn_enabled`, `tier0_database_relational_enabled`, and the other `tier0_*_stub_enabled` / related keys) live in `inventory/group_vars/all.yml`; turning them on does not provision resources—it only prints guidance unless you extend those roles (see [Disaster recovery process](#disaster-recovery-process)).

## Security notes

- **Ingress:** The placeholder security group defines **no** inbound rules (so **no SSH/RDP** from the Internet by default). **Egress** is `0.0.0.0/0` (all protocols), which is a common default for outbound-only traffic; tighten in Phase 2 if your standard forbids it. For bastion-style VMs, add a **separate** security group and reference it via `security_groups` on that VM entry.

**RHEL / Windows:** RHEL on-demand AMIs are billed via AWS/Red Hat terms; Windows Server AMIs incur license charges. Neither template opens **RDP (3389)** or **SSH (22)** on the placeholder SG—add rules in Phase 2. For a Windows AMI you provide yourself, set **`os: windows`** so wait timeout and tags match the OS even if you pass **`ami`** explicitly.
- **Secrets:** Do not commit secrets. Use `ansible-vault` for future sensitive values; see `inventory/group_vars/vault.yml.example`.
- **Check mode:** Most EC2/IAM/S3 modules support check mode. `community.aws.config_recorder` does **not**; Ansible will **skip** those tasks under `--check` and emit a warning.

## Example runs

```bash
ansible-galaxy collection install -r requirements.yml
export AWS_PROFILE=dev-tier0
ansible-playbook playbooks/tier0.yml --check
ansible-playbook playbooks/tier0.yml -e @examples/tier0-extra-vars-all-gates-false.yml --check
# Layer-aligned run: network foundation, then validation (requires VPC facts from a prior apply or full run)
ansible-playbook playbooks/tier0.yml --tags dr_layer_1_network,dr_layer_7_validation -e tier0_dr_validation_enabled=true
```
