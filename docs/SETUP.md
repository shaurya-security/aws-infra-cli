# Setup

## Prerequisites

| Requirement | Notes |
|---|---|
| Bash 5+ | Check with `bash --version` |
| AWS CLI v2 | [Install guide](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) |
| AWS credentials | IAM user with EC2, VPC, and IAM read permissions |
| ssh-agent | Must be running for Bastion jump to work |

---

## AWS CLI configuration

```bash
aws configure
# AWS Access Key ID:     <your key>
# AWS Secret Access Key: <your secret>
# Default region name:  ap-south-1
# Default output format: json
```

Verify the configuration:

```bash
aws sts get-caller-identity
```

---

## SSH agent setup

The `ssh_bastion` and `ssh_webserver` commands use SSH agent forwarding. The agent must be running before you source any scripts.

```bash
eval "$(ssh-agent -s)"
```

The toolkit will load the key automatically the first time you call `ssh_bastion` or `ssh_webserver`.

---

## Cloning and sourcing

```bash
git clone https://github.com/your-username/aws-infra-cli.git
cd 03-tools-aws-bash-cli

# Source the top-level orchestration script.
# It chains all dependencies automatically.
source scripts/infra.sh
```

You do not need to source individual scripts. `infra.sh` sources `instance.sh`, which sources `sg.sh`, and so on down the chain.

> ⚠️ **Known issue:** the sourcing chain currently references a fixed `$HOMELESS` path (`$HOME/scratch`) rather than resolving each script's location relative to `scripts/`, and `vpc.sh` still points at the pre-rename `common.sh` filename (`com_arg.sh`) in its own `source` line. Both are leftovers from local development and are tracked as a fix, not treated as cosmetic — see [`docs/BUGS.md`](BUGS.md) for the kind of issue this project documents rather than hides. If `source scripts/infra.sh` fails to find a module for you, symlink or copy the contents of `scripts/` into `$HOME/scratch/` as a workaround until this is resolved upstream.

---

## Region and naming

All defaults live in `scripts/common.sh`:

```bash
REGION="ap-south-1"
AZ="${REGION}a"

VPC_NAME=("shaurya-vpc" "shoumya-vpc" "rahul-vpc")
DEFAULT_INSTANCE_TYPE="t3.micro"
```

Edit this file before running if you want a different region, AZ, or instance type.

---

## Cost note

`t3.micro` instances in `ap-south-1` cost approximately $0.01/hour each. The toolkit is designed for short sessions: create, experiment, delete. Running `auto_delete_environment` when done removes all billable resources.

**Stop instances when not in use:**

```bash
stop_all_instances
```

**Full teardown when done with the session:**

```bash
auto_delete_environment
```

---

## Verify your environment before running

```bash
# AWS credentials working
aws sts get-caller-identity

# Region correct
aws ec2 describe-availability-zones --query 'AvailabilityZones[].ZoneName'

# No leftover resources from a previous run
aws ec2 describe-vpcs --filters "Name=isDefault,Values=false"
```
