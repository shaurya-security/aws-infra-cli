# Architecture

## Network topology

```
Internet
    │
    │  (port 22 from your IP only)
    ▼
Internet Gateway
    │
    ▼
┌─────────────────────────────────────────────────────────┐
│  VPC  10.0.0.0/16                                       │
│                                                         │
│  ┌──────────────────────────┐                           │
│  │  Public Subnet           │                           │
│  │  10.0.1.0/24             │                           │
│  │                          │                           │
│  │  Bastion EC2             │  ← public IP assigned     │
│  │  SG: bastion-sg          │  ← SSH from your IP only  │
│  └──────────┬───────────────┘                           │
│             │                                           │
│             │  SSH  (agent forwarding)                  │
│             │  NAT  (ip_forward + iptables MASQUERADE)  │
│             ▼                                           │
│  ┌──────────────────────────┐                           │
│  │  Private Subnet          │                           │
│  │  10.0.2.0/24             │                           │
│  │                          │                           │
│  │  WebServer EC2           │  ← no public IP           │
│  │  SG: webserver-sg        │  ← SSH/HTTP from Bastion  │
│  └──────────────────────────┘                           │
│                                                         │
└─────────────────────────────────────────────────────────┘
```

---

## Script dependency chain

```
infra.sh
    └── instance.sh
            └── sg.sh
                    └── route_tables.sh
                                └── dns_igw.sh
                                        └── subnet.sh
                                                └── vpc.sh
                                                        └── com_arg.sh
```

Each script sources only the one directly below it. `com_arg.sh` is the single source of truth for all configuration, paths, and shared functions.

---

## Module responsibilities

| Script | Manages |
|---|---|
| `com_arg.sh` | Global config, name pools, DB paths, color functions, `next_name()` |
| `vpc.sh` | VPC create / list / select / delete |
| `subnet.sh` | Subnet create / list / select / delete, auto CIDR assignment |
| `dns_igw.sh` | Internet Gateway, DNS attribute settings |
| `route_tables.sh` | Route tables, routes, subnet associations |
| `sg.sh` | Security groups, ingress rules, predefined SG setups |
| `instance.sh` | Key pairs, AMI cache, EC2 launch, NAT, SSH shortcuts |
| `infra.sh` | Orchestration: `create_environment`, `list_environment`, `auto_delete_environment` |

---

## Local database schema

State is stored in flat, pipe-delimited files under `database/`. No external database or query tool required.

| File | Format |
|---|---|
| `vpcs.db` | `vpc-id\|name` |
| `dns.db` | `vpc-id\|name\|dns-support\|dns-hostnames` |
| `subnets.db` | `subnet-id\|name\|type\|vpc-id\|cidr-octet` |
| `igws.db` | `igw-id\|name` |
| `igw_attach.db` | `igw-id\|igw-name\|vpc-id\|vpc-name` |
| `routes.db` | `rtb-id\|name\|vpc-id` |
| `routes_inventory.db` | `rtb-id\|rt-name\|destination-cidr\|gateway-id\|state` |
| `associations.db` | `assoc-id\|rtb-id\|rt-name\|subnet-id\|is-main` |
| `security_groups.db` | `sg-id\|name\|description\|vpc-id` |
| `sg_rules.db` | `sg-id\|sg-name\|protocol\|port\|cidr\|source-sg-id` |
| `ec2.db` | `instance-id\|name\|subnet-id\|sg-id\|state` |
| `ami.db` | `ami-id` |

Counter files under `database/counters/` track the current index into each name pool.

---

## Security group chain

Security groups are chained by source-group reference, not by IP address. This means access rules follow the SG identity, not any specific IP.

```
Your IP  ──── SSH ──►  bastion-sg
                           │
              SSH, HTTP  ──►  webserver-sg
                                  │
                    PostgreSQL  ──►  database-sg
```

The `bastion-sg` is the only group with a public IP-based rule. Everything else allows access only from the group above it.

---

## NAT instance flow

When `enable_nat_instance` is called, the Bastion is configured as a software NAT gateway:

```
WebServer (10.0.2.x)
    │
    │  0.0.0.0/0 route in private route table
    ▼
Bastion ENI  (source/destination check disabled)
    │
    │  net.ipv4.ip_forward = 1
    ▼
Bastion OS
    │
    │  iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
    ▼
Internet Gateway
    │
    ▼
Internet
```

The `enable_nat_instance` function is idempotent. It checks the current state of each configuration step before making changes and skips anything already in place.

---

## Cleanup dependency order

AWS enforces strict dependency ordering on resource deletion. The `auto_delete_environment` function follows this order:

```
1.  EC2 instances        (wait for full termination before proceeding)
2.  SG rules             (must be removed before SG can be deleted)
3.  Security groups      (deleted in reverse creation order)
4.  Routes               (custom routes in route tables)
5.  Route table assocs   (subnets must be disassociated first)
6.  Route tables
7.  IGW detachments      (IGW must be detached before deleted)
8.  Internet Gateways
9.  Subnets
10. VPCs
```

Skipping any step results in AWS returning a dependency error.

---

## Auto-naming and auto-CIDR

Names are drawn from pools defined in `com_arg.sh`. The `next_name()` function reads a counter file, returns the name at that index, and increments the counter.

```bash
VPC_NAME=("shaurya-vpc" "shoumya-vpc" "rahul-vpc")
```

CIDR assignment for subnets is automatic. The third octet starts at `1` and increments based on the highest existing value in `subnets.db`:

```
First subnet:   10.0.1.0/24
Second subnet:  10.0.2.0/24
Third subnet:   10.0.3.0/24
```

No manual CIDR input required.
