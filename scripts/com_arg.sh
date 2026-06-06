#!/bin/bash

# com_arg.sh
#
# Central configuration for aws-infra-cli.
# All scripts source this file (directly or transitively).
# Edit this file to change region, instance type, or name pools.

# ---------------------------------------------------------------------------
# Region and AZ
# ---------------------------------------------------------------------------

REGION="ap-south-1"
AZ="${REGION}a"

# ---------------------------------------------------------------------------
# Name pools
# Consumed in order by next_name(). Counters stored in COUNTER_DIR.
# ---------------------------------------------------------------------------

VPC_NAME=("shaurya-vpc" "shoumya-vpc" "rahul-vpc")
SUBNET_NAME=("public-subnet" "private-subnet")
SUBNET_TYPE=("public" "private")
IGW_NAME=("Shaurya-igw" "shoumya-igw" "rahul-igw")
RT_NAME=("public-rtb" "private-rtb")

# ---------------------------------------------------------------------------
# CIDR defaults
# ---------------------------------------------------------------------------

cidr="0.0.0.0/0"           # default destination for public route table → IGW
cidr_block="10.0.0.0/16"   # default VPC CIDR block

# ---------------------------------------------------------------------------
# Fixed resource names
# ---------------------------------------------------------------------------

BASTION_NAME="shaurya-bastion"
WEBSERVER_NAME="shaurya-webserver"
DATABASE_NAME="shaurya-database"

BASTION_SG_NAME="${BASTION_NAME}-sg"
WEBSERVER_SG_NAME="${WEBSERVER_NAME}-sg"
DATABASE_SG_NAME="${DATABASE_NAME}-sg"

# ---------------------------------------------------------------------------
# EC2 defaults
# ---------------------------------------------------------------------------

KEY_NAME="shaurya-bastion-key"
KEY_PATH="$HOME/.ssh/${KEY_NAME}.pem"
DEFAULT_AMI_NAME="amzn2-ami-hvm-*-x86_64-gp2"
DEFAULT_INSTANCE_TYPE="t3.micro"

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

HOMELESS="$HOME/scratch"
COUNTER_DIR="$HOMELESS/database/counters"

mkdir -p "$HOMELESS/database"
mkdir -p "$HOME/.ssh"
mkdir -p "$COUNTER_DIR"

# ---------------------------------------------------------------------------
# Database file paths
# ---------------------------------------------------------------------------

VPC_DB="$HOMELESS/database/vpcs.db"
DNS_DB="$HOMELESS/database/dns.db"
SUBNET_DB="$HOMELESS/database/subnets.db"
IGW_DB="$HOMELESS/database/igws.db"
IGW_ATTACH_DB="$HOMELESS/database/igw_attach.db"
ROUTE_TABLE_DB="$HOMELESS/database/routes.db"
ROUTES_DB="$HOMELESS/database/routes_inventory.db"
ASSOC_DB="$HOMELESS/database/associations.db"
SG_DB="$HOMELESS/database/security_groups.db"
SG_RULES_DB="$HOMELESS/database/sg_rules.db"
EC2_DB="$HOMELESS/database/ec2.db"
AMI_DB="$HOMELESS/database/ami.db"

# Create files if they do not exist
[ ! -f "$VPC_DB" ]        && touch "$VPC_DB"
[ ! -f "$DNS_DB" ]        && touch "$DNS_DB"
[ ! -f "$SUBNET_DB" ]     && touch "$SUBNET_DB"
[ ! -f "$IGW_DB" ]        && touch "$IGW_DB"
[ ! -f "$IGW_ATTACH_DB" ] && touch "$IGW_ATTACH_DB"
[ ! -f "$ROUTE_TABLE_DB" ] && touch "$ROUTE_TABLE_DB"
[ ! -f "$ROUTES_DB" ]     && touch "$ROUTES_DB"
[ ! -f "$ASSOC_DB" ]      && touch "$ASSOC_DB"
[ ! -f "$SG_DB" ]         && touch "$SG_DB"
[ ! -f "$SG_RULES_DB" ]   && touch "$SG_RULES_DB"
[ ! -f "$EC2_DB" ]        && touch "$EC2_DB"
[ ! -f "$AMI_DB" ]        && touch "$AMI_DB"

# ---------------------------------------------------------------------------
# Color definitions
# ---------------------------------------------------------------------------

BLUE='\e[38;5;39m'
GREEN='\e[38;5;46m'
YELLOW='\e[38;5;226m'
RED='\e[38;5;196m'
ORANGE='\e[38;5;208m'
NC='\e[0m'

# ---------------------------------------------------------------------------
# Output functions
# ---------------------------------------------------------------------------

info() {
    echo -e "\n${BLUE}[*] $1${NC}"
}

success() {
    echo -e "${GREEN}[+] $1${NC}"
}

error() {
    echo -e "${RED}[-] $1${NC}"
}

prompt() {
    echo -ne "${YELLOW}$1${NC}"
}

warn() {
    echo -e "${ORANGE}[!] $1${NC}"
}

header() {
    local text="$1"
    local width=60
    local padding=$(( width - ${#text} - 2 ))
    local left=$(( padding / 2 ))
    local right=$(( padding - left ))

    printf "\n${BLUE}%s %s %s${NC}\n" \
        "$(printf '%*s' "$left" '' | tr ' ' '=')" \
        "$text" \
        "$(printf '%*s' "$right" '' | tr ' ' '=')"
}

# ---------------------------------------------------------------------------
# Database validation helpers
# ---------------------------------------------------------------------------

check_vpc_db() {
    [ ! -s "$VPC_DB" ] && { error "No saved VPCs"; return 1; }
    return 0
}

check_dns_db() {
    [ ! -s "$DNS_DB" ] && { error "No saved DNS configs"; return 1; }
    return 0
}

check_subnet_db() {
    [ ! -s "$SUBNET_DB" ] && { error "No saved subnets"; return 1; }
    return 0
}

check_igw_db() {
    [ ! -s "$IGW_DB" ] && { error "No saved Internet Gateways"; return 1; }
    return 0
}

check_igw_attach_db() {
    [ ! -s "$IGW_ATTACH_DB" ] && { error "No saved IGW Attachments"; return 1; }
    return 0
}

check_route_db() {
    [ ! -s "$ROUTE_TABLE_DB" ] && { error "No saved Route Tables"; return 1; }
    return 0
}

check_routes_inventory() {
    [ ! -s "$ROUTES_DB" ] && { error "No saved routes"; return 1; }
    return 0
}

check_assoc_db() {
    [ ! -s "$ASSOC_DB" ] && { error "No saved associations"; return 1; }
    return 0
}

check_sg_db() {
    [ ! -s "$SG_DB" ] && { error "No saved Security Groups"; return 1; }
    return 0
}

check_sg_rules_db() {
    [ ! -s "$SG_RULES_DB" ] && { error "No saved SG rules"; return 1; }
    return 0
}

check_ec2_db() {
    [ ! -s "$EC2_DB" ] && { error "No saved EC2 instances"; return 1; }
    return 0
}

# ---------------------------------------------------------------------------
# Name pool function
#
# Usage: next_name POOL_VAR_NAME counter_key
# Example: vpc_name=$(next_name VPC_NAME vpc)
#
# Reads the counter for `counter_key`, returns the name at that index from
# the named array, then increments the counter.
# ---------------------------------------------------------------------------

next_name() {
    local pool_name="$1"
    local key="$2"
    local counter_file="$COUNTER_DIR/${key}.count"

    local idx=0
    [ -f "$counter_file" ] && idx=$(cat "$counter_file")

    local ref="${pool_name}[$idx]"
    local name="${!ref}"

    if [ -z "$name" ]; then
        error "Name pool exhausted for $key"
        return 1
    fi

    echo $(( idx + 1 )) > "$counter_file"
    echo "$name"
}
