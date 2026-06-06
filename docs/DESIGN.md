# Design Decisions

These are the decisions made during the build that were not obvious at the start. Each one has a reason.

---

## 1. Flat `.db` files instead of JSON or a database

State is stored in pipe-delimited plain text files.

```
vpc-0abc123|shaurya-vpc
subnet-0def456|public-subnet|public|vpc-0abc123|1
```

**Why:** Standard Unix tools — `grep`, `sed`, `awk`, `head`, `tail`, `nl` — work directly on this format. No `jq`, no SQLite, no parsing library required. The files are also directly human-readable, which matters for debugging.

**Trade-off:** No nested data. One record per line. For a toolkit operating on at most a handful of resources, this is sufficient.

---

## 2. `grep -Fv` for deletion instead of `sed`

When removing a record from a `.db` file, the toolkit uses:

```bash
grep -Fv "$exact_line" "$DB" > "$DB.tmp" && mv "$DB.tmp" "$DB"
```

**Why:** `sed` uses `/` as its default delimiter. CIDR blocks (`0.0.0.0/0`, `10.0.2.0/24`) contain `/`, which breaks sed patterns silently or produces unexpected errors. `grep -F` performs exact fixed-string matching with no regex interpretation, so CIDR blocks are safe.

Alternate sed delimiter `\|...\|d` works but is less readable and easy to get wrong under quoting pressure.

---

## 3. Sourcing chain, not parallel sourcing

All scripts form a single chain:

```
infra.sh → instance.sh → sg.sh → route_tables.sh → dns_igw.sh → subnet.sh → vpc.sh → com_arg.sh
```

**Why:** Each script sources only its immediate dependency. This prevents variables from being overwritten by duplicate sourcing. The original design sourced multiple scripts independently, which caused variable collisions when two scripts both declared `DB="..."`.

---

## 4. `select_*()` functions output variables, not return values

Each `select_*()` function sets global variables directly rather than returning values through stdout:

```bash
select_vpc() {
    # ... selection logic ...
    IFS='|' read -r vpc_id vpc_name <<< "$line"
    # vpc_id and vpc_name are now available to the caller
}
```

**Why:** Bash functions can only return an integer exit code. Returning structured data (ID + name) through stdout would require the caller to capture and parse it, adding friction. Setting variables directly is cleaner for this use case, where all callers are within the same sourced environment.

---

## 5. Auto-selection when only one resource exists

All `select_*()` functions check the line count before prompting:

```bash
count=$(wc -l < "$DB")

if [ "$count" -eq 1 ]; then
    line=$(head -n 1 "$DB")
    info "Auto-selected: $name"
else
    list_resources
    prompt "Select number: "
    read n
    line=$(sed -n "${n}p" "$DB")
fi
```

**Why:** During `create_environment`, there is typically exactly one VPC, one subnet, one route table at each selection point. Prompting the user to confirm the obvious answer every time adds friction without adding safety.

---

## 6. NAT instance instead of NAT Gateway

The toolkit configures the Bastion EC2 as a software NAT instance rather than using AWS's managed NAT Gateway.

**Why for this project:** The educational value is high. Configuring a NAT instance requires understanding source/destination check, Linux IP forwarding (`net.ipv4.ip_forward`), `iptables MASQUERADE`, and route table manipulation. Each of these is a concept that a cloud security practitioner needs to understand.

**Production note:** A managed NAT Gateway is simpler to operate and more resilient. It would be the right choice in a production environment where learning the internals is not the goal.

---

## 7. Idempotent NAT setup

`enable_nat_instance` checks the current state before making any change:

```bash
source_dest_check=$(aws ec2 describe-network-interfaces ... --query '...SourceDestCheck')

if [ "$source_dest_check" = "False" ]; then
    success "Already disabled"
else
    aws ec2 modify-network-interface-attribute --no-source-dest-check
fi
```

The same pattern applies to the route check and the SG rule check.

**Why:** During development, this function was run multiple times across different sessions. A non-idempotent version would fail on the second run or create duplicate rules. Checking before acting makes the function safe to run repeatedly.

---

## 8. Storing instance ID instead of querying by tag

EC2 instances are looked up by their stored ID from `ec2.db`, not by tag filter:

```bash
bastion_id=$(awk -F'|' -v name="$BASTION_NAME" '$2==name{print $1; exit}' "$EC2_DB")
aws ec2 describe-instances --instance-ids "$bastion_id"
```

**Why:** Tag-based filters return all instances with a matching tag, including terminated ones. AWS retains terminated instance records for a period after termination. During development, querying by tag returned a terminated instance first, which had no ENI — breaking the NAT setup function. Querying by stored ID is unambiguous.

---

## 9. Auto-CIDR assignment

The third octet for each subnet is determined by reading the highest existing octet from `subnets.db` and incrementing it:

```bash
subnet_octet=$(
    awk -F'|' 'NF >= 5 && $5 ~ /^[0-9]+$/ { if ($5 > max) max = $5 }
               END { if (max == "") print 1; else print max + 1 }' "$SUBNET_DB"
)
```

**Why:** Manual CIDR input is error-prone and unnecessary for a sequential subnet layout. This approach guarantees non-overlapping `/24` blocks within the `10.0.0.0/16` range without any user input.

---

## 10. `delete_all_*` functions as the cleanup foundation

Every resource type has a `delete_all_*` function that iterates the corresponding `.db` file and deletes each entry. These functions track failures separately from successes and return a non-zero exit code if any deletion fails.

**Why:** `auto_delete_environment` calls these functions in sequence and stops on the first failure. This prevents attempting to delete a VPC while subnets still exist, which AWS would reject. The dependency order in `auto_delete_environment` is the cleanup contract.
