# database/

This directory is created automatically when you source any script in the toolkit.

It holds the local state files that track every AWS resource created by the toolkit. All files are plain text, pipe-delimited, one record per line.

## Files created at runtime

| File | Contents |
|---|---|
| `vpcs.db` | `vpc-id\|name` |
| `dns.db` | `vpc-id\|name\|dns-support\|dns-hostnames` |
| `subnets.db` | `subnet-id\|name\|type\|vpc-id\|cidr-octet` |
| `igws.db` | `igw-id\|name` |
| `igw_attach.db` | `igw-id\|igw-name\|vpc-id\|vpc-name` |
| `routes.db` | `rtb-id\|name\|vpc-id` |
| `routes_inventory.db` | `rtb-id\|rt-name\|destination-cidr\|gateway-id\|state` |
| `associations.db` | `assoc-id\|rtb-id\|rt-name\|subnet-id\|is-main` |
| `security_groups.db` | `sg-id\|name\|description\|vpc-id` |
| `sg_rules.db` | `sg-id\|sg-name\|protocol\|port\|cidr\|source-sg-id` |
| `ec2.db` | `instance-id\|name\|subnet-id\|sg-id\|state` |
| `ami.db` | `ami-id` |

## counters/

The `counters/` subdirectory holds one counter file per name pool (e.g. `vpc.count`, `subnet.count`). Each file contains a single integer: the index of the next name to draw from the corresponding pool in `com_arg.sh`.

## These files are excluded from version control

`.gitignore` excludes all `*.db` and `*.count` files. They contain real AWS resource IDs tied to your account and should not be committed.
