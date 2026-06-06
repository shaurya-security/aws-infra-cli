# Changelog

A chronological record of what was built each day and what changed. Written in plain terms, not conventional semver — this was a learning project, not a product release.

---

## Day 1 — First VPC script

Built a single script to create a VPC and store its ID in a local file. Fixed resource naming was hardcoded. No error handling.

What worked: the basic create → store → list loop.
What didn't: using a generic variable name `DB` that would collide with every other script sourced later.

---

## Day 2 — Variable collision fix + validation bug

Two bugs discovered and fixed.

First: multiple scripts all used `DB` as their database variable. Sourcing both scripts in the same shell caused the second to overwrite the first. Renamed to `VPC_DB`, `SUBNET_DB`, etc.

Second: `check_*_db()` functions were missing `return 0` at the end. In Bash, the exit code of a function is the exit code of its last executed statement. Without an explicit `return 0`, the validation check returned failure even when the database file existed and had data.

---

## Day 3 — Subnet module + AZ fix

Added `subnet.sh` with auto CIDR assignment — the third octet increments from the maximum stored value rather than requiring manual input.

Discovered that `--availability-zone "$REGION"` was wrong: `ap-south-1` is a region identifier, not an AZ. Fixed to `AZ="${REGION}a"`.

---

## Day 4 — IGW and DNS module

Added `dns_igw.sh` covering Internet Gateway creation, VPC attachment, and DNS attribute configuration. All three steps are required for EC2 instances to receive public hostnames and for public routing to function.

---

## Day 5 — Route tables, associations, and the sed CIDR bug

Added `route_tables.sh` for route table creation, route creation, and subnet association.

Hit a blocking bug: `sed -i "/^$rt_id|.*|$destination_cidr|/d"` failed because `0.0.0.0/0` contains `/`, which clashes with sed's default delimiter. Attempted the alternate delimiter form `\|...\|d` — works but fragile. Replaced sed entirely with `grep -Fv` for all record deletion. Fixed string matching, no regex, no escaping required.

---

## Day 6 — Security groups

Added `sg.sh` with three predefined security group setups (Bastion, WebServer, Database) chained by source-group reference. The Bastion SG fetches the current public IP automatically using `checkip.amazonaws.com` rather than requiring it to be typed.

---

## Day 7 — EC2, key pairs, NAT, SSH

Added `instance.sh` covering key pair management (create once, reuse on subsequent runs), AMI caching (avoid repeated describe-images calls), EC2 launch, and the full NAT instance configuration.

NAT configuration initially appeared to work but packets from the WebServer were being dropped. Root cause: the Bastion SG only allowed TCP port 22. Forwarded packets from the private subnet were arriving on the Bastion's ENI and getting blocked. Fixed by adding a protocol `-1` (all traffic) rule for the private subnet CIDR.

Added SSH shortcuts: `ssh_bastion` and `ssh_webserver` with automatic SG IP refresh before each connection.

---

## Day 8 — Centralized config, name pools, auto-selection, orchestration

Restructured everything into `com_arg.sh` as the single source of all configuration.

Added name pools with counter-based cycling — no more hardcoded resource names.

Added auto-selection logic to all `select_*()` functions: when only one resource exists in a `.db` file, it is selected automatically without prompting. This made `create_environment` fully non-interactive for the common single-environment case.

Added `infra.sh` as the orchestration layer: `create_environment`, `list_environment`, `auto_delete_environment`.

Confirmed: running `create_environment` followed by `auto_delete_environment` completes a full cycle cleanly.

---

## Verified run — 2026-06-06

Full cycle confirmed on Fedora → AWS ap-south-1:

- `create_environment` completed in 88 seconds with no errors
- `ssh_bastion` connected immediately, SG auto-updated with current IP
- `ssh_webserver` jumped through Bastion to private WebServer (`10.0.2.5`)
- NAT bootstrap applied to Bastion; `ping google.com` from WebServer went from 100% loss to 0% loss at ~2.5ms RTT
- `auto_delete_environment` completed in 80 seconds, all 10 resource types removed cleanly in dependency order

Terminal output preserved in `demo/`.

---

## Documentation pass

After the code was complete, all documentation was written: README, ARCHITECTURE, DESIGN, BUGS, SETUP, STORY, CHANGELOG.

The bugs documented in `BUGS.md` are the actual bugs encountered during the build, in the order they were encountered.
