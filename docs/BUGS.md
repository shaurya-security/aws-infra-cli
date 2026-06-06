# Bugs and Fixes

A record of the real bugs encountered during development, what caused each one, and how it was resolved. Kept here because the mistakes are as instructive as the solutions.

---

## 1. Variable collision across sourced scripts

**Cause:** Multiple scripts each declared:

```bash
DB="$HOME/scratch/vpcs.db"    # in vpc.sh
DB="$HOME/scratch/subnets.db" # in subnet.sh
```

When both scripts were sourced, whichever was sourced last would overwrite `DB`. The first script would then operate on the wrong file.

**Symptom:** `list_vpcs` reported "No saved VPCs" even when `vpcs.db` contained data.

**Fix:** Each script now uses a prefixed variable name:

```bash
VPC_DB="$HOMELESS/database/vpcs.db"
SUBNET_DB="$HOMELESS/database/subnets.db"
```

All twelve database paths are defined once in `com_arg.sh`.

---

## 2. `check_*_db()` missing `return 0`

**Cause:**

```bash
check_vpc_db() {
    [ ! -s "$VPC_DB" ] && {
        error "No saved VPCs"
        return 1
    }
    # no return 0 here
}
```

In Bash, a function's exit code is the exit code of the last command executed. When the condition `[ ! -s "$VPC_DB" ]` is false (the file exists and is non-empty), the function returns the exit code of the `[` test itself — which is `1` on a false condition.

**Symptom:** Functions using `check_vpc_db || return` would exit immediately even when the database was valid.

**Fix:**

```bash
check_vpc_db() {
    [ ! -s "$VPC_DB" ] && {
        error "No saved VPCs"
        return 1
    }
    return 0
}
```

---

## 3. `nl` + `read` parsing failure

**Cause:**

```bash
nl -w2 -s'. ' "$DB" | while IFS='|' read -r num rest
```

`nl` with separator `'. '` produces:

```
 1. vpc-0abc123|shaurya-vpc
```

When `IFS='|'` splits this, `num` gets `" 1. vpc-0abc123"` and `rest` gets `"shaurya-vpc"`. The `vpc_id` is trapped inside `num`.

**Symptom:** Variables parsed from the line were empty or incorrect.

**Fix:** Use `|` as the `nl` separator to match the `IFS` delimiter:

```bash
nl -w2 -s'|' "$VPC_DB" | while IFS='|' read -r num vpc_id vpc_name
```

Now `num`, `vpc_id`, and `vpc_name` each receive exactly one field.

---

## 4. `sed` breaking on CIDR slashes

**Cause:**

```bash
sed -i "/^$rt_id|.*|$destination_cidr|/d" "$ROUTES_DB"
```

`destination_cidr` was `0.0.0.0/0`. The `/` characters inside the pattern broke sed's `/pattern/` delimiter.

**Symptom:** `sed: unknown command: '.'`

**Fix (attempted):** Alternate delimiter `\|pattern\|d` — works but fragile under quoting.

**Final fix:** Replaced sed with `grep -Fv`:

```bash
grep -Fv "$rt_id|$rt_name|$destination_cidr|$gateway_id|$state" \
    "$ROUTES_DB" > "$ROUTES_DB.tmp"
mv "$ROUTES_DB.tmp" "$ROUTES_DB"
```

`-F` means fixed string (no regex), so `/` characters are matched literally.

---

## 5. Duplicate sourcing overwriting variables

**Cause:** `subnet.sh` contained:

```bash
source "$HOME/scratch/vpc.sh"
```

And in another terminal session, the user also ran:

```bash
source vpc.sh && source subnet.sh
```

`vpc.sh` was sourced twice in the same shell environment.

**Symptom:** Variables set by the first sourcing were overwritten unpredictably.

**Fix:** Source only the top of the chain. `infra.sh` sources `instance.sh`, which sources `sg.sh`, and so on. Calling `source scripts/infra.sh` is sufficient; individual scripts do not need to be sourced separately.

---

## 6. Missing `--region` in AWS CLI calls

**Cause:** AWS CLI commands were copied without the `--region` flag.

**Symptom:** `Could not connect to the endpoint URL` or operations running against the wrong region.

**Fix:** `REGION="ap-south-1"` is defined in `com_arg.sh`. Every AWS CLI call in every script now includes `--region "$REGION"`.

---

## 7. Region string used as availability zone

**Cause:**

```bash
--availability-zone "$REGION"
```

`REGION` was set to `"ap-south-1"`, which is a region identifier, not an AZ.

**Symptom:** AWS returned `InvalidAvailabilityZone: The availability zone 'ap-south-1' does not exist`.

**Fix:**

```bash
AZ="${REGION}a"
--availability-zone "$AZ"
```

---

## 8. Duplicate counter entries in `.env` file

**Cause:** An early version appended to a shared `.env` file on every resource creation:

```bash
echo "VPC_COUNT=$X" >> aws.env
```

**Symptom:** The file accumulated multiple `VPC_COUNT=` lines. Only the last line was effective when the file was sourced.

**Fix:** Abandoned the `.env` approach entirely. Resources are tracked in `.db` files (one record per line). The count of any resource type is always `wc -l < "$DB"`.

---

## 9. Tag-based query returning terminated instances

**Cause:**

```bash
--filters "Name=tag:Name,Values=shaurya-bastion"
```

AWS retains terminated instance records. When a Bastion was terminated and a new one launched with the same tag, the filter returned both. The terminated instance appeared first in some responses.

**Symptom:** `enable_nat_instance` failed because the ENI query returned `None` — the terminated instance had no attached ENI.

**Fix:** Instance IDs are stored in `ec2.db` on launch and looked up directly:

```bash
bastion_id=$(awk -F'|' -v name="$BASTION_NAME" '$2==name{print $1; exit}' "$EC2_DB")
aws ec2 describe-instances --instance-ids "$bastion_id"
```

---

## 10. Bare section header treated as a command

**Cause:**

```bash
SSH SHORTCUTS
```

written as a comment without the `#` prefix.

**Symptom:** `bash: SSH: command not found` on every sourcing of `instance.sh`.

**Fix:**

```bash
# SSH SHORTCUTS
```

---

## 11. `IFS` parse only in the `else` branch

**Cause:**

```bash
if [ "$count" -eq 1 ]; then
    line=$(head -n 1 "$VPC_DB")
else
    list_vpcs
    read n
    line=$(sed -n "${n}p" "$VPC_DB")
    IFS='|' read -r vpc_id vpc_name <<< "$line"  # only here
fi
```

The auto-selected path set `line` but never parsed it.

**Symptom:** `vpc_id` and `vpc_name` were empty after auto-selection.

**Fix:** Parse once, outside both branches:

```bash
if [ "$count" -eq 1 ]; then
    line=$(head -n 1 "$VPC_DB")
else
    list_vpcs
    read n
    line=$(sed -n "${n}p" "$VPC_DB")
fi

[ -z "$line" ] && { error "Invalid selection"; return 1; }
IFS='|' read -r vpc_id vpc_name <<< "$line"
```

---

## 12. NAT SG not allowing traffic from private subnet

**Cause:** The Bastion security group only permitted TCP port 22 from the operator's home IP. When the WebServer sent outbound packets through the Bastion for NAT, those packets arrived on the Bastion's ENI and were dropped by the security group.

**Symptom:** `ping 8.8.8.8` from the WebServer timed out even after enabling `ip_forward` and `iptables MASQUERADE`.

**Fix:** Added an allow-all rule for the private subnet CIDR:

```bash
aws ec2 authorize-security-group-ingress \
    --group-id "$bastion_sg" \
    --protocol -1 \
    --cidr 10.0.2.0/24
```

This allows any protocol from the private subnet to reach the Bastion for forwarding.
