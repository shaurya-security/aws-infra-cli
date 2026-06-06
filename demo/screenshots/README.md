# Screenshots

Real terminal captures from a complete run on 2026-06-06, ap-south-1 (Mumbai).

---

## create-environment (5 shots)

Full `create_environment` run, split across pages in execution order.

### 01 — VPC, public subnet, IGW, attachment
![VPC subnet IGW](create-environment/01-vpc-subnet-igw.png)

VPC created (`10.0.0.0/16`), public subnet created (`10.0.1.0/24`), Internet Gateway created and attached. Auto-selection fires immediately — only one VPC exists, so it is selected without prompting.

---

### 02 — Route table, public route, DNS, Bastion SG
![Route table DNS Bastion SG](create-environment/02-route-table-dns-bastion-sg.png)

Public route table created and associated with the public subnet. Default route `0.0.0.0/0 → IGW` added. DNS support and hostnames enabled on the VPC. Bastion security group created with SSH locked to current operator IP (fetched automatically from `checkip.amazonaws.com`).

---

### 03 — WebServer SG, Database SG, private subnet, private route table
![WebServer Database SG private subnet](create-environment/03-webserver-database-sg-private-subnet.png)

WebServer SG created — SSH and HTTP allowed only from Bastion SG (source-group reference, not an IP). Database SG created — PostgreSQL allowed only from WebServer SG. Private subnet created (`10.0.2.0/24`, CIDR auto-assigned). Private route table created.

---

### 04 — EC2 launch, idempotent association skip, NAT configuration
![EC2 launch NAT config](create-environment/04-ec2-launch-nat-config.png)

Key point: `Already associated: public-rtb → public-subnet, skipping` — the toolkit detects the existing association and skips it rather than failing. Bastion launched in public subnet (public IP assigned). WebServer launched in private subnet (no public IP). Source/destination check disabled on Bastion ENI. NAT route added to private route table.

---

### 05 — NAT complete, completion timestamp
![NAT complete 88s](create-environment/05-nat-complete-88s.png)

Private subnet SG rule added to Bastion SG (allows all traffic from `10.0.2.0/24` for NAT forwarding). Bootstrap script printed for Bastion. Full environment provisioned in **88 seconds**.

---

## list-environment (4 shots)

`list_environment` output showing all 12 tracked resource types.

### 01 — VPC, DNS, subnets, IGW
![VPC DNS subnets IGW](list-environment/01-vpc-dns-subnets-igw.png)

VPC with DNS support and hostnames enabled. Public and private subnets with correct CIDRs and types. IGW tracked with attachment.

---

### 02 — Route tables, routes, associations
![Route tables routes associations](list-environment/02-route-tables-routes-associations.png)

Two route tables. Public route: `0.0.0.0/0 → igw-...` (internet-facing). Private route: `0.0.0.0/0 → eni-...` (Bastion ENI acting as NAT — not an IGW). Both subnets correctly associated, neither marked as main.

---

### 03 — Security groups and SG rules
![Security groups SG rules](list-environment/03-security-groups-sg-rules.png)

Three security groups. Rules visible in plain text — source-group references (`SOURCE SG:`) show the chain rather than hardcoded IPs. Rule 5: `-1/all` from `10.0.2.0/24` on Bastion SG is the NAT forwarding rule.

---

### 04 — EC2 instances
![EC2 instances](list-environment/04-ec2-instances.png)

Bastion: `STATE: running`, `PUBLIC IP: 13.207.149.74`, `PRIVATE IP: 10.0.1.163`. WebServer: `STATE: running`, `PUBLIC IP: None`, `PRIVATE IP: 10.0.2.5`. The `None` on the WebServer confirms it has no internet-facing exposure.

---

## nat-bootstrap (4 shots)

Before and after proof of NAT, with the bootstrap sequence on the Bastion.

### 01 — Ping before NAT (100% loss)
![Ping before NAT](nat-bootstrap/01-ping-before-nat-100pct-loss.png)

From `ip-10-0-2-5` (private WebServer, no public IP): `ping google.com` → 4 packets transmitted, 0 received, 100% packet loss. The private subnet has the NAT route configured at the AWS level, but the Bastion OS has not yet enabled IP forwarding or `iptables MASQUERADE`.

---

### 02 — Bootstrap script on Bastion (part 1)
![Bootstrap part 1](nat-bootstrap/02-bootstrap-script-bastion-p1.png)

On `ip-10-0-1-163` (Bastion, public IP `13.207.149.74`): `net.ipv4.ip_forward` enabled via `sysctl`, written to `/etc/sysctl.conf` for persistence. `iptables MASQUERADE` rule added. `yum install iptables-services` begins.

---

### 03 — Bootstrap script on Bastion (part 2)
![Bootstrap part 2](nat-bootstrap/03-bootstrap-script-bastion-p2-iptables-save.png)

`iptables-services` installed. `service iptables save` → `[OK]`. Rules written to `/etc/sysconfig/iptables`, surviving reboots. Session exits.

---

### 04 — Ping after NAT (0% loss, 2.5ms)
![Ping after NAT](nat-bootstrap/04-ping-after-nat-0pct-loss.png)

Same private WebServer (`ip-10-0-2-5`, no public IP): `ping google.com` → 4 packets transmitted, 4 received, **0% packet loss**, RTT avg 2.54ms. The private EC2 now has outbound internet access routed through the Bastion ENI.

---

## delete-environment (4 shots)

Full `auto_delete_environment` teardown in correct dependency order.

### 01 — EC2 termination, wait, SG rule revocation
![EC2 terminate SG rules](delete-environment/01-ec2-terminate-sg-rules.png)

Both instances terminated. `aws ec2 wait instance-terminated` blocks until fully gone before proceeding. All 5 SG rules revoked — CIDR rules, source-group rules, and the all-protocol NAT rule.

---

### 02 — Security groups, routes, associations, route tables
![SGs routes associations route tables](delete-environment/02-sgs-routes-associations-route-tables.png)

SGs deleted in reverse creation order (Database → WebServer → Bastion). Both routes deleted. Both subnet associations removed. Both route tables deleted.

---

### 03 — IGW detach, IGW delete, subnets, VPC, completion
![IGW subnets VPC 80s](delete-environment/03-igw-subnets-vpc-80s.png)

IGW detached from VPC before deletion (required order). Both subnets deleted. VPC deleted. `Environment cleaned up in 80s`. The final line `./total_vpc.sh` shows only the AWS default VPC remains — nothing left from the toolkit run.

---

### 04 — list_environment after delete (all empty)
![List after delete](delete-environment/04-list-after-delete-all-empty.png)

`list_environment` immediately after teardown: every resource type returns `[-] No saved ...`. All 12 local databases are empty. The environment is fully gone from both AWS and local state.
