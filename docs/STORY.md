# Story

## Where this started

In Phase 4 of a nine-phase self-directed cybersecurity and cloud learning roadmap, I completed a guided AWS CLI lab. The lab covered the full stack: VPC, subnets, internet gateway, route tables, security groups, EC2, S3, IAM, CloudTrail. I ran every command. I saw every resource created.

When it was done, I couldn't reproduce any of it on my own.

I recognized the gap but didn't immediately go back to fix it. Phases 5 and 6 followed — cloud security, SOC workflows, SIEM. Confidence rebuilt on different ground. The AWS gap stayed.

---

## The moment the gap became a blocker

Phase 7 is the project phase. The second planned project is a cloud detection lab: two EC2 instances acting as attacker and victim, Wazuh monitoring on AWS, CloudTrail and VPC Flow Logs feeding into detection workflows.

When I sat down to start it, I realized I did not know how to build the infrastructure.

Not in the "I need to look this up" sense. In the "I have no reliable mental model of how these pieces connect" sense.

---

## The decision

Rather than work around the gap, I stopped the project and decided to close it first.

The plan: rebuild the entire Phase 4 infrastructure without guidance, but this time automate it. Force myself to understand every component by writing the code that creates and destroys it.

Cloud is the main direction. Weak control over AWS infrastructure is not acceptable.

---

## What the build looked like

Eight days. Starting from a single VPC script with a hardcoded name and no error handling. Ending with a toolkit that creates a complete environment, tracks every resource in local state files, and tears everything down in the correct dependency order — all from a single command.

The work was not linear. Variable collisions sent me back to restructure naming across all scripts. A `sed` delimiter bug introduced at day five cost an afternoon. The NAT instance appeared to work, then silently failed because the security group was blocking forwarded packets. Each bug is documented in [BUGS.md](BUGS.md).

---

## What the toolkit became

By day eight, `create_environment` provisions:

- VPC with DNS enabled
- Public and private subnets with automatically assigned CIDR blocks
- Internet Gateway, attached and routed
- Two route tables, each associated with the correct subnet
- Three security groups, chained by source-group reference
- A key pair (created once, reused on subsequent runs)
- Bastion EC2 in the public subnet with a dynamically detected home IP in the SG
- WebServer EC2 in the private subnet with no public IP

Optional: the Bastion can be configured as a NAT instance in a single command, giving the private subnet outbound internet access.

`auto_delete_environment` reverses all of this cleanly, in the exact dependency order AWS requires.

---

## What changed

Before this build, AWS infrastructure was something I had done with guidance. After it, it is something I understand.

The Wazuh-on-AWS project, which triggered this detour, is next.
