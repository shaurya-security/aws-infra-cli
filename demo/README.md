# Demo

Real terminal output from a complete cycle run on 2026-06-06, ap-south-1 (Mumbai).

---

## Log files

| File | Contents |
|---|---|
| `create-environment.log` | Full `create_environment` run — VPC through EC2 launch, NAT configured, SSH into Bastion |
| `nat-bootstrap.log` | Before/after NAT: first ping from WebServer fails, bootstrap runs on Bastion, second ping succeeds |
| `list-environment.log` | `list_environment` output — all 12 resource types, with real IDs from the run |
| `delete-environment.log` | Full `auto_delete_environment` teardown — every resource type removed in dependency order |

---

## What the logs show

**create-environment.log**

The auto-selection lines are worth reading: `Already associated: public-rtb → public-subnet, skipping`. The toolkit checks before acting, not after. Key pair and AMI are reused from cache — the tool remembers what exists across sessions. NAT is configured inside `create_environment` as part of the normal sequence, not as a separate step.

**nat-bootstrap.log**

This is the clearest proof of how the architecture works. The private WebServer (`10.0.2.5`, no public IP) cannot reach the internet before the Bastion is configured as a NAT instance. After enabling `ip_forward` and adding the `iptables MASQUERADE` rule on the Bastion, the same WebServer reaches google.com with no packet loss. The route table, the source/destination check, the SG rule allowing private subnet traffic — all of it had to be in place first.

**list-environment.log**

The WebServer shows `PUBLIC IP: None`. The private route table shows `GATEWAY: eni-0b37df429cb37aaa1` — a Bastion ENI, not an IGW. The SG rules show source-group references rather than IP addresses, which is how the security group chain actually works.

**delete-environment.log**

The dependency order is the knowledge. Instances must fully terminate before security groups can be deleted (ENI dependency). SG rules must be revoked before SGs can be deleted. IGW must be detached before it can be deleted. Subnets before VPC. The teardown log shows each of these steps completing before the next begins.

---

## Screenshots

All 20 screenshots are in [`screenshots/README.md`](screenshots/README.md) — one file, inline, in order. Function code first, terminal output after, for each operation. Scroll straight through the full run.

Covers: `create_environment` (function + 5 terminal shots) → `list_environment` (function + 4 shots) → NAT bootstrap before/after → `auto_delete_environment` (function + 4 shots) → empty state confirmed.

---

## Environment details

| Resource | Value |
|---|---|
| Region | ap-south-1 (Mumbai) |
| VPC | vpc-029d4b62a3f880a54 / 10.0.0.0/16 |
| Public subnet | subnet-06e0257b5d69acc87 / 10.0.1.0/24 |
| Private subnet | subnet-08ae3bf09256b7622 / 10.0.2.0/24 |
| Bastion | i-0c077a3b44ab9fdc0 / 13.207.149.74 / 10.0.1.163 |
| WebServer | i-06838cc83d36754fe / 10.0.2.5 (no public IP) |
| Instance type | t3.micro |
| AMI | ami-00c5d5e886a26d124 (Amazon Linux 2) |
