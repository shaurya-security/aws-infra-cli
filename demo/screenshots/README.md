# Screenshots

Real terminal captures from a complete run on 2026-06-06, ap-south-1 (Mumbai).

All images are inline — scroll through the full run from top to bottom.

---

## create_environment

The function itself — 14 independent functions called in dependency order. Each one handles its own state, its own error checking, its own cleanup. The orchestration is a wrapper over work that was already done.

![create_environment function](create-environment/00-create-environment-function.png)

---

### 01 — VPC, public subnet, IGW, attachment

VPC created (`10.0.0.0/16`), public subnet assigned `10.0.1.0/24` (CIDR auto-incremented, no manual input). IGW created and attached. Auto-selection fires — only one VPC exists, selected without prompting.

![VPC subnet IGW](create-environment/01-vpc-subnet-igw.png)

---

### 02 — Route table, public route, DNS, Bastion SG

Public route table created and associated with the public subnet. Default route `0.0.0.0/0 → IGW` added. DNS support and hostnames enabled. Bastion SG created — SSH locked to current operator IP fetched automatically from `checkip.amazonaws.com`.

![Route table DNS Bastion SG](create-environment/02-route-table-dns-bastion-sg.png)

---

### 03 — WebServer SG, Database SG, private subnet, private route table

WebServer SG — SSH and HTTP from Bastion SG only (source-group reference, not an IP). Database SG — PostgreSQL from WebServer SG only. Private subnet created (`10.0.2.0/24`). Private route table created.

![WebServer Database SG private subnet](create-environment/03-webserver-database-sg-private-subnet.png)

---

### 04 — EC2 launch, idempotent association skip, NAT configuration

`Already associated: public-rtb → public-subnet, skipping` — the toolkit checks before acting. Bastion launched in public subnet with a public IP. WebServer launched in private subnet with none. Source/destination check disabled on Bastion ENI. NAT route added to private route table pointing at Bastion ENI.

![EC2 launch NAT config](create-environment/04-ec2-launch-nat-config.png)

---

### 05 — NAT complete, completion timestamp

Private subnet SG rule added to Bastion SG — allows all traffic from `10.0.2.0/24` through for forwarding. Full environment provisioned. Timestamp printed. `ssh_bastion` fires automatically.

![NAT complete](create-environment/05-nat-complete-88s.png)

---
---

## list_environment

The function — one call per resource type, each pulling from its local `.db` file. No AWS queries, no waiting.

![list_environment function](list-environment/00-list-environment-function.png)

---

### 01 — VPC, DNS, subnets, IGW

VPC with DNS support and hostnames enabled. Public and private subnets with correct CIDRs and types. IGW tracked with its attachment record.

![VPC DNS subnets IGW](list-environment/01-vpc-dns-subnets-igw.png)

---

### 02 — Route tables, routes, associations

Two route tables. Public route: `0.0.0.0/0 → igw-...`. Private route: `0.0.0.0/0 → eni-...` — a Bastion ENI, not an IGW. Both subnets correctly associated, neither marked as main.

![Route tables routes associations](list-environment/02-route-tables-routes-associations.png)

---

### 03 — Security groups and SG rules

Three security groups. Rules show source-group references (`SOURCE SG:`) — the chain is enforced by identity, not by IP address. Rule 5: `-1/all` from `10.0.2.0/24` on Bastion SG is the NAT forwarding rule added by `enable_nat_instance`.

![Security groups SG rules](list-environment/03-security-groups-sg-rules.png)

---

### 04 — EC2 instances

Bastion: `STATE: running`, `PUBLIC IP: 13.207.149.74`, `PRIVATE IP: 10.0.1.163`. WebServer: `STATE: running`, `PUBLIC IP: None`, `PRIVATE IP: 10.0.2.5`. `None` on the WebServer is intentional — no internet-facing exposure.

![EC2 instances](list-environment/04-ec2-instances.png)

---
---

## NAT bootstrap

The clearest proof of what the architecture actually does.

---

### 01 — Ping before NAT (100% loss)

From `ip-10-0-2-5` — the private WebServer with no public IP. The AWS-level NAT route is already in place, but the Bastion OS has not yet enabled IP forwarding or `iptables MASQUERADE`. The packets leave the WebServer and go nowhere.

![Ping before NAT](nat-bootstrap/01-ping-before-nat-100pct-loss.png)

---

### 02 — Bootstrap on Bastion (part 1)

On `ip-10-0-1-163` — the Bastion. `net.ipv4.ip_forward` enabled via `sysctl` and written to `/etc/sysctl.conf` for persistence. `iptables MASQUERADE` rule added. `iptables-services` install begins.

![Bootstrap part 1](nat-bootstrap/02-bootstrap-script-bastion-p1.png)

---

### 03 — Bootstrap on Bastion (part 2)

Install complete. `service iptables save` → `[OK]`. Rules written to `/etc/sysconfig/iptables`, surviving reboots.

![Bootstrap part 2](nat-bootstrap/03-bootstrap-script-bastion-p2-iptables-save.png)

---

### 04 — Ping after NAT (0% loss, 2.5ms)

Same private WebServer. Same command. `ping google.com` → 4 packets transmitted, 4 received, 0% packet loss, 2.54ms RTT. The private EC2 reaches the internet through the Bastion ENI.

![Ping after NAT](nat-bootstrap/04-ping-after-nat-0pct-loss.png)

---
---

## auto_delete_environment

The function — dependency order enforced by the sequence itself. Each step failing stops the next from running. Instances before SGs. SG rules before SGs. IGW detach before IGW delete. Subnets before VPC.

![auto_delete_environment function](delete-environment/00-delete-environment-function.png)

---

### 01 — EC2 termination, wait, SG rule revocation

Both instances terminated. `aws ec2 wait instance-terminated` holds until fully gone — skipping this step causes SG deletion to fail due to ENI dependencies. All 5 SG rules revoked.

![EC2 terminate SG rules](delete-environment/01-ec2-terminate-sg-rules.png)

---

### 02 — Security groups, routes, associations, route tables

SGs deleted in reverse creation order (Database → WebServer → Bastion). Both routes deleted. Both subnet associations removed. Both route tables deleted.

![SGs routes associations route tables](delete-environment/02-sgs-routes-associations-route-tables.png)

---

### 03 — IGW detach, IGW delete, subnets, VPC, completion

IGW detached before deletion. Both subnets deleted. VPC deleted. `./total_vpc.sh` at the bottom shows only the AWS default VPC remains — nothing left from the toolkit run.

![IGW subnets VPC completion](delete-environment/03-igw-subnets-vpc-80s.png)

---

### 04 — list_environment after delete

Every resource type returns `[-] No saved ...`. All 12 local databases are empty. The environment is gone from both AWS and local state.

![List after delete](delete-environment/04-list-after-delete-all-empty.png)
