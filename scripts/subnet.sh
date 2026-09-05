#!/bin/bash

# subnet.sh
#
# Functions:
#   create_subnet        — create a subnet with auto-assigned CIDR
#   list_subnets         — display all locally tracked subnets
#   select_subnet        — auto-select (if one) or prompt user
#   delete_subnet        — delete the most recently created subnet
#   delete_all_subnets   — delete every tracked subnet (no prompts)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/vpc.sh"


create_subnet() {
    select_vpc || return

    local subnet_name subnet_type subnet_octet

    subnet_name=$(next_name SUBNET_NAME subnet)
    subnet_type=$(next_name SUBNET_TYPE type)

    if [ -s "$SUBNET_DB" ]; then
        subnet_octet=$(
            awk -F'|' '
                NF >= 5 && $5 ~ /^[0-9]+$/ {
                    if ($5 > max) max = $5
                }
                END {
                    if (max == "") print 1
                    else print max + 1
                }
            ' "$SUBNET_DB"
        )
    else
        subnet_octet=1
    fi

    info "Creating subnet: $subnet_name (10.0.$subnet_octet.0/24, $subnet_type)..."

    subnet_id=$(aws ec2 create-subnet \
        --region "$REGION" \
        --vpc-id "$vpc_id" \
        --cidr-block "10.0.$subnet_octet.0/24" \
        --availability-zone "$AZ" \
        --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$subnet_name}]" \
        --query 'Subnet.SubnetId' \
        --output text)

    if [ $? -ne 0 ]; then
        error "Failed to create subnet"
        return 1
    fi

    echo "$subnet_id|$subnet_name|$subnet_type|$vpc_id|$subnet_octet" >> "$SUBNET_DB"

    success "Subnet created"
    echo "  ID   : $subnet_id"
    echo "  NAME : $subnet_name"
    echo "  CIDR : 10.0.$subnet_octet.0/24"
    echo "  TYPE : $subnet_type"
    echo "  VPC  : $vpc_id"
}


list_subnets() {
    check_subnet_db || return

    header "SAVED SUBNETS"

    nl -w2 -s'|' "$SUBNET_DB" | while IFS='|' read -r num subnet_id subnet_name subnet_type vpc_id subnet_octet; do
        echo "  $num.  NAME : $subnet_name"
        echo "       ID   : $subnet_id"
        echo "       TYPE : $subnet_type"
        echo "       CIDR : 10.0.$subnet_octet.0/24"
        echo "       VPC  : $vpc_id"
        echo
    done
}


select_subnet() {
    check_subnet_db || return 1

    local count line n
    count=$(wc -l < "$SUBNET_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$SUBNET_DB")
        IFS='|' read -r subnet_id subnet_name subnet_type vpc_id subnet_octet <<< "$line"
        info "Auto-selected Subnet: $subnet_name"
    else
        list_subnets
        prompt "Select subnet number: "
        read n
        line=$(sed -n "${n}p" "$SUBNET_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r subnet_id subnet_name subnet_type vpc_id subnet_octet <<< "$line"
    return 0
}


delete_subnet() {
    check_subnet_db || return

    local line subnet_id subnet_name subnet_type vpc_id subnet_octet
    line=$(tail -n 1 "$SUBNET_DB")
    IFS='|' read -r subnet_id subnet_name subnet_type vpc_id subnet_octet <<< "$line"

    info "Deleting $subnet_name ($subnet_id)..."

    aws ec2 delete-subnet \
        --region "$REGION" \
        --subnet-id "$subnet_id"

    if [ $? -eq 0 ]; then
        sed -i "/^$subnet_id|/d" "$SUBNET_DB"

        if [ -f "$COUNTER_DIR/subnet.count" ]; then
            local cur; cur=$(cat "$COUNTER_DIR/subnet.count")
            (( cur > 0 )) && echo $(( cur - 1 )) > "$COUNTER_DIR/subnet.count"
        fi
        if [ -f "$COUNTER_DIR/type.count" ]; then
            local cur; cur=$(cat "$COUNTER_DIR/type.count")
            (( cur > 0 )) && echo $(( cur - 1 )) > "$COUNTER_DIR/type.count"
        fi

        success "Deleted successfully"
        return 0
    else
        error "Failed to delete subnet"
        return 1
    fi
}


delete_all_subnets() {
    check_subnet_db || return 0

    info "Deleting ALL subnets..."

    local failed=0 deleted=0 error_msg
    local subnet_count
    subnet_count=$(wc -l < "$SUBNET_DB")
    info "Found $subnet_count subnet(s) to delete"

    while IFS='|' read -r subnet_id subnet_name subnet_type vpc_id subnet_octet; do
        info "Deleting subnet: $subnet_name ($subnet_id)"

        if error_msg=$(aws ec2 delete-subnet \
            --region "$REGION" \
            --subnet-id "$subnet_id" 2>&1)
        then
            success "  Deleted: $subnet_name"
            sed -i "/^$subnet_id|/d" "$SUBNET_DB"
            (( deleted++ ))
        else
            warn "  Failed to delete: $subnet_name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$SUBNET_DB")

    if (( failed == 0 )); then
        success "All $deleted subnet(s) deleted successfully"
        rm -f "$COUNTER_DIR/subnet.count" "$COUNTER_DIR/type.count"
        return 0
    else
        warn "$failed subnet(s) failed to delete, $deleted deleted"
        warn "Check for dependencies (instances, ENIs, route table associations, etc.)"
        return 1
    fi
}
