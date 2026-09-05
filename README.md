<p align="center">
  <img src="demo/screenshots/banner_aws_infra_cli.png" alt="aws-infra-cli" width="100%">
</p>

<h1 align="center">AWS Infrastructure CLI</h1>

<p align="center">
A Bash CLI toolkit for managing AWS infrastructure — built from the AWS CLI up, with no Terraform, no CloudFormation, no console.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Bash-5%2B-4EAA25?style=flat-square&logo=gnubash&logoColor=white" alt="Bash">
  <img src="https://img.shields.io/badge/AWS%20CLI-v2-FF9900?style=flat-square&logo=amazonaws&logoColor=white" alt="AWS CLI">
  <img src="https://img.shields.io/badge/AWS-VPC-FF9900?style=flat-square&logo=amazonaws&logoColor=white" alt="AWS">
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT">
  <img src="https://img.shields.io/badge/Status-Active-success?style=flat-square" alt="Status">
</p>

---

## 🧭 Where this fits

Project **3** of 9 in a self-directed cloud/security learning roadmap — *Foundations → Infrastructure → Detection → Automation.*

| # | Project | Relationship to this one |
|---|---|---|
| 1 | Sec Cloud Foundations | The gap this project was built to close (see [Background](#-background)) |
| 2 | Sec Wazuh SSH Detection | Sibling project — detection engineering track |
| **3** | **Tools AWS Bash CLI** | **This repo** |
| 4 | Sec AWS Wazuh Pipeline | **Consumes this toolkit** — provisions the EC2 host for the CloudTrail + VPC Flow Logs pipeline |
| 5 | Sec Wazuh Active Response | **Consumes this toolkit** — provisions the EC2 host for detection → containment |

This toolkit isn't a detection or infrastructure-as-code project itself. It's the reusable AWS CLI layer that projects 4 and 5 build on top of, so their READMEs can focus on Wazuh and skip re-deriving VPC plumbing.

---

Every AWS resource has its own independent function. `create_vpc`, `create_subnet`, `authorize_ingress`, `launch_bastion`, `ssh_webserver` — each works standalone, tracks its own state locally, and composes cleanly with everything else.

`create_environment` is one of those compositions. **It is not the point.**

---

## 📖 Background

This grew out of a failed attempt to rebuild Phase 4 AWS infrastructure from memory. The guided lab had covered everything. The understanding hadn't stuck.

Rather than work around the gap, I stopped the next project and rebuilt from scratch — one resource at a time, no guidance, just the AWS CLI reference. The functions accumulated because the problems did.

📄 See [`docs/STORY.md`](docs/STORY.md) for the full account.

---

## 🔍 What it actually is

Eight modules covering every layer of AWS networking and compute. **Each module is independently usable.**

| Need this? | Run this |
|---|---|
| One subnet | `create_subnet` |
| Revoke one SG rule | `revoke_ingress` |
| SSH into the WebServer | `ssh_webserver` — detects your IP, updates the SG rule, connects through the Bastion in one step |

A custom environment is just another shell function:

```bash
create_lab() {
    create_vpc
    create_subnet
    create_subnet
    create_igw
    attach_igw
    create_route_table
    create_route
    launch_bastion
    launch_webserver
}
```

The toolkit does not distinguish between "manual" and "automated" workflows.
`create_environment` is simply a predefined composition of the same primitives.

Adjust the name pool in `common.sh`. Run it. Done. The orchestration is just another wrapper.

`create_environment` works the same way — **14 functions** called in the correct sequence:

```
Subnets → Route Tables → IGW → Routes → DNS
```

The dependency order *is* the knowledge. The automation is a consequence.

---

## 🏗️ Infrastructure the full environment builds

```
VPC (10.0.0.0/16)
├── Public Subnet  (10.0.1.0/24)  →  Bastion EC2   (public IP, SSH from your IP only)
├── Private Subnet (10.0.2.0/24)  →  WebServer EC2 (private IP, SSH via Bastion)
├── Internet Gateway
├── Route Tables    (public: 0.0.0.0/0 → IGW  |  private: 0.0.0.0/0 → Bastion ENI)
└── Security Groups (chained: Bastion → WebServer → Database)
```

> 💡 The Bastion can be configured as a **NAT instance**, giving the private subnet outbound internet access without a managed NAT Gateway.

This is also the exact shape of infrastructure projects 4 and 5 need — an EC2 host reachable for agent installs, sitting behind a security group chain. `create_environment` (or a smaller custom composition) is how that host gets provisioned.

---

## 📦 Functions by module

<details open>
<summary><strong>vpc.sh</strong> — VPC lifecycle</summary>

`create_vpc` · `list_vpcs` · `select_vpc` · `delete_vpc` · `delete_all_vpcs`
</details>

<details open>
<summary><strong>subnet.sh</strong> — Subnet lifecycle, auto CIDR assignment</summary>

`create_subnet` · `list_subnets` · `select_subnet` · `delete_subnet` · `delete_all_subnets`
</details>

<details open>
<summary><strong>dns_igw.sh</strong> — Internet Gateway + DNS settings</summary>

`create_igw` · `attach_igw` · `detach_igw` · `enable_dns` · `disable_dns` · `detach_all_igws` · `delete_all_igws`
</details>

<details open>
<summary><strong>route_tables.sh</strong> — Route tables, routes, associations</summary>

`create_route_table` · `create_route` · `associate_route_table` · `disassociate_route_table` · `delete_all_routes` · `delete_all_route_tables` · `delete_all_associations`
</details>

<details open>
<summary><strong>sg.sh</strong> — Security groups and ingress rules</summary>

`create_security_group` · `authorize_ingress` · `revoke_ingress` · `list_rules` · `create_bastion_sg` · `create_webserver_sg` · `create_database_sg` · `delete_all_rules` · `delete_all_sgs`
</details>

<details open>
<summary><strong>instance.sh</strong> — EC2, key pairs, NAT, SSH shortcuts</summary>

`launch_bastion` · `launch_webserver` · `launch_instance` · `enable_nat_instance` · `ssh_bastion` · `ssh_webserver` · `refresh_bastion_access_in_sg` · `start_all_instances` · `stop_all_instances` · `delete_all_instances`
</details>

<details open>
<summary><strong>infra.sh</strong> — Orchestration</summary>

`create_environment` · `list_environment` · `auto_delete_environment`
</details>

---

## 🎬 Demo

A complete cycle was run on **2026-06-06**. Full terminal output and screenshots are in [`demo/`](demo/).

📸 [`demo/screenshots/README.md`](demo/screenshots/README.md) is one scrollable file — function source first, then terminal output, for each operation. The three orchestration functions (`create_environment`, `list_environment`, `auto_delete_environment`) are shown as code screenshots so the structure of the tool is visible alongside what it produces.

> **The NAT proof** is the most concrete part: `ping google.com` from a private EC2 with no public IP —
> **100% loss** before the Bastion bootstrap → **0% loss** after.
> The route table, the source/destination check, and the `iptables MASQUERADE` rule — all of it visible in the logs.

---

## 🚀 Quick start

```bash
# Prerequisites: AWS CLI v2 configured, Bash 5+, ssh-agent running

git clone https://github.com/your-username/aws-infra-cli.git
cd 03-tools-aws-bash-cli

source scripts/infra.sh
```

From there, every function is available in your shell. Call them individually or run `create_environment` for the full stack.

📄 See [`docs/SETUP.md`](docs/SETUP.md) for prerequisites and configuration.

---

## 🗂️ Repository layout

```
03-tools-aws-bash-cli/
├── scripts/
│   ├── common.sh          # Central config: name pools, DB paths, color functions
│   ├── vpc.sh             # VPC lifecycle
│   ├── subnet.sh          # Subnet lifecycle, auto CIDR assignment
│   ├── dns_igw.sh         # Internet Gateway + DNS settings
│   ├── route_tables.sh    # Route tables, routes, subnet associations
│   ├── sg.sh              # Security groups and ingress rules
│   ├── instance.sh        # EC2, key pairs, NAT, SSH shortcuts
│   └── infra.sh           # Orchestration: create / list / delete
├── docs/
│   ├── SETUP.md           # Prerequisites and configuration
│   ├── ARCHITECTURE.md    # Component design and NAT flow
│   ├── DESIGN.md          # Key design decisions
│   ├── BUGS.md            # Mistakes made and how each was fixed
│   └── STORY.md           # How this got built
├── demo/
│   ├── *.log              # Terminal output from a full create → use → delete cycle
│   └── screenshots/       # Terminal output captures, organized by operation
├── database/              # Runtime state (.db files, excluded from git)
│   └── counters/
├── CHANGELOG.md
├── LICENSE
├── .gitignore
└── README.md
```

---

## 💾 How state is tracked

Each resource ID is stored locally in a pipe-delimited `.db` file on creation and removed on deletion. **No querying AWS by tag** — tag-based filters return terminated instances, which caused real bugs during development (documented in [`docs/BUGS.md`](docs/BUGS.md)).

| File | Schema |
|---|---|
| `database/vpcs.db` | `vpc-id\|name` |
| `database/subnets.db` | `subnet-id\|name\|type\|vpc-id\|cidr-octet` |
| `database/security_groups.db` | `sg-id\|name\|description\|vpc-id` |
| `database/ec2.db` | `instance-id\|name\|subnet-id\|sg-id\|state` |

**Twelve** `.db` files in total. State survives session resets. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the full schema.

---

## ⚙️ Tech stack

| Layer | Details |
|---|---|
| **Language** | Bash 5+ |
| **Cloud** | AWS CLI v2 |
| **State** | Flat pipe-delimited `.db` files |
| **SSH** | Agent forwarding, jump through Bastion |
| **NAT** | Bastion as NAT instance (source/dest check disabled, `iptables MASQUERADE`) |

---

## ✅ Project status

- [x] Full networking stack: VPC, subnets, IGW, route tables, security groups
- [x] Compute: key pair management, AMI caching, EC2 launch and lifecycle
- [x] NAT: Bastion as NAT instance with idempotent setup
- [x] SSH: automatic SG IP refresh before every connection
- [x] Cleanup: full teardown in correct dependency order
- [ ] CloudTrail integration *(picked up in project 4 — [Sec AWS Wazuh Pipeline](#-where-this-fits))*
- [ ] S3 bucket management *(planned)*
- [ ] IAM least-privilege templates *(planned)*

---

## 📄 License

MIT
