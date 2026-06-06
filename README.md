# aws-infra-cli

A Bash-based CLI toolkit for provisioning and tearing down a full AWS VPC stack — entirely through the AWS CLI, with no Terraform or CloudFormation.

Built during Phase 7 of a self-directed cybersecurity and cloud learning journey, after completing a guided AWS lab and realizing the understanding hadn't stuck. This toolkit is the unguided rebuild: every component understood, scripted, and owned.

---

## What it does

One command provisions a complete, working AWS environment:

```bash
source scripts/infra.sh
create_environment
```

One command destroys it cleanly, in the correct dependency order:

```bash
auto_delete_environment
```

---

## Infrastructure created

```
VPC (10.0.0.0/16)
├── Public Subnet  (10.0.1.0/24)  →  Bastion EC2  (public IP, SSH from your IP only)
├── Private Subnet (10.0.2.0/24)  →  WebServer EC2 (private IP, SSH via Bastion)
├── Internet Gateway
├── Route Tables   (public: 0.0.0.0/0 → IGW  |  private: 0.0.0.0/0 → Bastion ENI)
└── Security Groups (chained: Bastion → WebServer → Database)
```

Optional: the Bastion can be configured as a NAT instance, giving the private subnet outbound internet access without a managed NAT Gateway.

---

## Key commands

| Command | What it does |
|---|---|
| `create_environment` | Creates the full stack in one shot |
| `list_environment` | Shows every tracked resource |
| `auto_delete_environment` | Destroys everything in dependency order |
| `launch_bastion` | Launches EC2 in the public subnet |
| `launch_webserver` | Launches EC2 in the private subnet |
| `enable_nat_instance` | Turns the Bastion into a NAT gateway |
| `ssh_bastion` | SSH into the Bastion (auto-updates SG with your current IP) |
| `ssh_webserver` | SSH into the WebServer via Bastion jump |

---

## Demo

A complete create → NAT → delete cycle was run on 2026-06-06. The full terminal output is in [`demo/`](demo/).

```
create_environment   →  88 seconds, zero errors
ssh_bastion          →  connected to 13.207.149.74
ssh_webserver        →  jumped through Bastion to 10.0.2.5 (private, no public IP)
ping google.com      →  100% loss before NAT bootstrap, 0% loss after (2.5ms RTT)
auto_delete_environment  →  80 seconds, all 10 resource types cleaned in dependency order
```

---

## Quick start

```bash
# Prerequisites: AWS CLI v2 configured, Bash 5+, ssh-agent running

git clone https://github.com/your-username/aws-infra-cli.git
cd aws-infra-cli

source scripts/infra.sh
create_environment
```

See [docs/SETUP.md](docs/SETUP.md) for full prerequisites and configuration.

---

## Repository layout

```
aws-infra-cli/
├── scripts/
│   ├── com_arg.sh        # Central config: name pools, DB paths, color functions
│   ├── vpc.sh            # VPC lifecycle
│   ├── subnet.sh         # Subnet lifecycle, auto CIDR assignment
│   ├── dns_igw.sh        # Internet Gateway + DNS settings
│   ├── route_tables.sh   # Route tables, routes, subnet associations
│   ├── sg.sh             # Security groups and ingress rules
│   ├── instance.sh       # EC2, key pairs, NAT, SSH shortcuts
│   └── infra.sh          # Orchestration: create / list / delete
├── docs/
│   ├── SETUP.md          # Prerequisites and configuration
│   ├── ARCHITECTURE.md   # Component design and NAT flow
│   ├── DESIGN.md         # Key design decisions
│   └── BUGS.md           # Mistakes made and how each was fixed
├── demo/
│   └── screenshots/      # Terminal output captures
├── database/             # Runtime state (.db files, excluded from git)
│   └── counters/
├── .gitignore
└── README.md
```

---

## Tech stack

| Layer | Details |
|---|---|
| Language | Bash 5+ |
| Cloud | AWS CLI v2 |
| State | Flat pipe-delimited `.db` files |
| SSH | Agent forwarding, `ProxyJump` through Bastion |
| NAT | Bastion as NAT instance (source/dest check disabled, `iptables MASQUERADE`) |

---

## How state is tracked

Rather than querying AWS on every operation, each resource ID is stored locally in a pipe-delimited `.db` file on creation and removed on deletion. This avoids tag-based lookups, which can return stale results from terminated instances.

```
database/vpcs.db            →  vpc-id|name
database/subnets.db         →  subnet-id|name|type|vpc-id|cidr-octet
database/security_groups.db →  sg-id|name|description|vpc-id
database/ec2.db             →  instance-id|name|subnet-id|sg-id|state
...
```

Twelve `.db` files in total. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the full schema.

---

## Why I built this

After Phase 4 (Cloud Fundamentals), I had run every AWS CLI command. I had not understood any of them well enough to reproduce the work without guidance.

Two phases later, heading into a Wazuh-on-AWS project, that gap became a blocker. Rather than working around it, I stopped and rebuilt from scratch — no tutorials, no guided sessions, just the AWS CLI reference and Bash.

The result is this toolkit. Every function exists because I needed it. Every bug documented in [docs/BUGS.md](docs/BUGS.md) is one I encountered and fixed.

---

## Project status

- [x] Full networking stack: VPC, subnets, IGW, route tables, security groups
- [x] Compute: key pair management, AMI caching, EC2 launch and lifecycle
- [x] NAT: Bastion as NAT instance with idempotent setup
- [x] SSH: one-command access with automatic SG IP refresh
- [x] Cleanup: full teardown in correct dependency order
- [ ] CloudTrail integration (planned)
- [ ] S3 bucket management (planned)
- [ ] IAM least-privilege templates (planned)

---

## License

MIT
