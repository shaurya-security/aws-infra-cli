#!/bin/bash

# vpc.sh
#
# Functions:
#   create_vpc        — create a VPC from the name pool
#   list_vpcs         — display all locally tracked VPCs
#   select_vpc        — auto-select (if one) or prompt user
#   delete_vpc        — delete the most recently created VPC
#   delete_all_vpcs   — delete every tracked VPC (no prompts)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"


create_vpc() {
    local vpc_name
    vpc_name=$(next_name VPC_NAME vpc)

    info "Creating VPC: $vpc_name"

    vpc_id=$(aws ec2 create-vpc \
        --region "$REGION" \
        --cidr-block "$cidr_block" \
        --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=$vpc_name}]" \
        --query 'Vpc.VpcId' \
        --output text)

    if [ $? -ne 0 ]; then
        error "Failed to create VPC"
        return 1
    fi

    echo "$vpc_id|$vpc_name" >> "$VPC_DB"

    success "VPC created"
    echo "  ID   : $vpc_id"
    echo "  NAME : $vpc_name"
    echo "  CIDR : $cidr_block"
}


list_vpcs() {
    check_vpc_db || return

    header "SAVED VPCS"

    nl -w2 -s'|' "$VPC_DB" | while IFS='|' read -r num vpc_id vpc_name; do
        echo "  $num.  NAME : $vpc_name"
        echo "       ID   : $vpc_id"
    done
}


select_vpc() {
    check_vpc_db || return 1

    local count line n
    count=$(wc -l < "$VPC_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$VPC_DB")
        IFS='|' read -r vpc_id vpc_name <<< "$line"
        info "Auto-selected VPC: $vpc_name"
    else
        list_vpcs
        prompt "Select VPC number: "
        read n
        line=$(sed -n "${n}p" "$VPC_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r vpc_id vpc_name <<< "$line"
    return 0
}


delete_vpc() {
    check_vpc_db || return

    local line vpc_id vpc_name
    line=$(tail -n 1 "$VPC_DB")
    IFS='|' read -r vpc_id vpc_name <<< "$line"

    info "Deleting $vpc_name ($vpc_id)..."

    if aws ec2 delete-vpc \
        --region "$REGION" \
        --vpc-id "$vpc_id"
    then
        sed -i "/^$vpc_id|/d" "$VPC_DB"
        sed -i "/^$vpc_id|/d" "$DNS_DB" 2>/dev/null

        if [ -f "$COUNTER_DIR/vpc.count" ]; then
            local cur
            cur=$(cat "$COUNTER_DIR/vpc.count")
            (( cur > 0 )) && echo $(( cur - 1 )) > "$COUNTER_DIR/vpc.count"
        fi

        success "Deleted successfully"
        return 0
    else
        error "Failed to delete VPC"
        return 1
    fi
}


delete_all_vpcs() {
    check_vpc_db || return 0

    info "Deleting ALL VPCs..."

    local failed=0 deleted=0 error_msg
    local vpc_count
    vpc_count=$(wc -l < "$VPC_DB")
    info "Found $vpc_count VPC(s) to delete"

    while IFS='|' read -r vpc_id vpc_name; do
        info "Deleting VPC: $vpc_name ($vpc_id)"

        if error_msg=$(aws ec2 delete-vpc \
            --region "$REGION" \
            --vpc-id "$vpc_id" 2>&1)
        then
            success "  Deleted: $vpc_name"
            sed -i "/^$vpc_id|/d" "$VPC_DB"
            sed -i "/^$vpc_id|/d" "$DNS_DB" 2>/dev/null
            (( deleted++ ))
        else
            warn "  Failed to delete: $vpc_name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$VPC_DB")

    if (( failed == 0 )); then
        success "All $deleted VPC(s) deleted successfully"
        rm -f "$COUNTER_DIR/vpc.count"
        return 0
    else
        warn "$failed VPC(s) failed to delete, $deleted deleted"
        warn "Check for dependencies (subnets, route tables, security groups, etc.)"
        return 1
    fi
}
