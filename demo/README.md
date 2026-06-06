# Demo

Real terminal output from a complete create → verify → NAT → delete cycle run on 2026-06-06.

---

## Files

| File | Contents |
|---|---|
| `create-environment.log` | Full `create_environment` run — VPC through EC2 launch, NAT configured, SSH into Bastion. Environment provisioned in **88 seconds**. |
| `nat-bootstrap.log` | Before/after proof of NAT: first ping from WebServer fails (100% loss), bootstrap script runs on Bastion, second ping succeeds (0% loss, ~2.5ms). |
| `list-environment.log` | `list_environment` output showing all 12 resource types tracked — VPC, DNS, subnets, IGW, route tables, routes, associations, security groups, SG rules, EC2 instances. |
| `delete-environment.log` | Full `auto_delete_environment` teardown — 10 resource types deleted in correct dependency order in **80 seconds**. |

---

## What the logs prove

**create-environment.log** shows:
- Auto-selection working (no prompts for VPC, IGW, SG when only one exists)
- Idempotent association check (`Already associated: public-rtb → public-subnet, skipping`)
- Key pair and AMI reuse from cache
- NAT configuration running automatically inside `create_environment`
- Full stack live in 88s

**nat-bootstrap.log** shows:
- Private WebServer (`10.0.2.5`, no public IP) with 100% packet loss before NAT
- Bootstrap script applied to Bastion (`10.0.1.163`)
- Same WebServer with 0% packet loss and 2.5ms RTT after NAT — routed through Bastion ENI

**list-environment.log** shows:
- Private subnet WebServer has `PUBLIC IP: None` — confirms no accidental public exposure
- Security group chain visible: Bastion ← home IP, WebServer ← Bastion SG, Database ← WebServer SG
- NAT route (`private-nat-route`) pointing to Bastion ENI (`eni-0b37df429cb37aaa1`)

**delete-environment.log** shows:
- Instances fully terminated before SG deletion begins (wait confirmed)
- All 5 SG rules revoked before SGs deleted
- SGs deleted in reverse order (Database → WebServer → Bastion)
- IGW detached before deleted
- Clean completion with no errors

---

## Screenshots

Terminal captures organized by operation in [`screenshots/`](screenshots/). See [`screenshots/README.md`](screenshots/README.md) for the full annotated index.

| Folder | Images | What it shows |
|---|---|---|
| `create-environment/` | 5 | Full provision sequence, auto-selection, NAT config |
| `list-environment/` | 4 | All 12 resource types, SG chain, WebServer `PUBLIC IP: None` |
| `nat-bootstrap/` | 4 | Before/after ping proof + Bastion bootstrap sequence |
| `delete-environment/` | 4 | Teardown order, empty state after |

---

## Environment details

| Resource | Value |
|---|---|
| Region | ap-south-1 (Mumbai) |
| VPC | vpc-029d4b62a3f880a54 / 10.0.0.0/16 |
| Public subnet | subnet-06e0257b5d69acc87 / 10.0.1.0/24 |
| Private subnet | subnet-08ae3bf09256b7622 / 10.0.2.0/24 |
| Bastion | i-0c077a3b44ab9fdc0 / 13.207.149.74 / 10.0.1.163 |
| WebServer | i-06838cc83d36754fe / 10.0.2.5 (private only) |
| Instance type | t3.micro |
| AMI | ami-00c5d5e886a26d124 (Amazon Linux 2) |
| Total create time | 88s |
| Total delete time | 80s |
