# Story

## Phase Breakdown

| Phase | Focus |
|---------|------|
| **01** | Linux command line, filesystem, users, permissions, package management, networking |
| **02** | Core cybersecurity concepts, authentication, encryption, access control, common attacks |
| **03** | Bash automation, Python utilities, log parsing, reusable scripting |
| **04** | AWS fundamentals, IAM, EC2, VPC, AWS CLI automation |
| **05** | Detection engineering, log analysis, cloud telemetry, detection logic |
| **06** | SIEM investigations, Wazuh, MITRE ATT&CK mapping, incident response workflows |

> **Phase 07 onward:** Project-based work applying the skills developed in the previous phases.

---

## Where this started

In Phase 4 of a nine-phase self-directed cybersecurity and cloud learning roadmap, I completed a guided AWS CLI lab. The lab covered the full stack: VPC, subnets, internet gateway, route tables, security groups, EC2, S3, IAM, CloudTrail. I ran every command. I saw every resource created.

When it was done, I couldn't reproduce any of it.

I recognized the gap but didn't immediately go back to fix it. Phases 5 and 6 followed — cloud security, SOC workflows, SIEM. Confidence rebuilt on different ground. The AWS gap stayed.

---

## The moment the gap became a blocker

Phase 7 is the project phase. The second planned project is a cloud detection lab: EC2, CloudTrail, VPC Flow Logs, Wazuh in AWS.

I sat down to start it. And realized I had no idea how to build the infrastructure.

Not in the "I need to look this up" sense. In the "I have no reliable mental model of how these pieces connect" sense.

Cloud is the main direction. That kind of gap isn't something to work around.

So the detection lab waited.

---

## What the build actually looked like

I didn't set out to build a toolkit. I set out to understand one resource at a time.

`aws ec2 create-vpc` gives you an ID and nothing else. So I wrote three lines to store it. Then I needed to select it later — five more lines. Deletion kept failing because I'd forgotten the dependency order — ten lines to track that.

Every error had a small fix. Every inconvenience had a small solution. The fixes accumulated. So did the functions.

Somewhere in the middle of all this, I found out Terraform exists. I kept going. I was already more than halfway through, and stopping felt wrong. Looking back — I'm not sure I'd have learned as much if I had started there. Every dependency order, every state file, every lifecycle rule: I felt each one break and fixed it.

By the time `create_vpc`, `create_subnet`, `create_igw`, and `create_route_table` each worked independently, wiring them into `create_environment` was one more small step.

That's what's in this repository. Not a planned toolkit. A rolling snowball.

---

## What changed

Before this build, AWS infrastructure was something I had done with guidance. After it, it is something I understand.

The cloud detection lab — the one that triggered this detour — is next.
