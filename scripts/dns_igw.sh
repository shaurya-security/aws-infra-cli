#!/bin/bash

# dns_igw.sh
#
# Functions:
#   create_igw          — create an Internet Gateway
#   list_igws           — display all locally tracked IGWs
#   select_igw          — auto-select or prompt
#   attach_igw          — attach an IGW to a VPC
#   list_igw_attachments
#   detach_igw
#   delete_igw
#   enable_dns          — enable DNS support and hostnames on a VPC
#   disable_dns
#   list_dns
#   detach_all_igws     — detach every tracked IGW (no prompts)
#   delete_all_igws     — delete every tracked IGW (no prompts)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/subnet.sh"


create_igw() {
    local igw_name
    igw_name=$(next_name IGW_NAME igw)

    info "Creating Internet Gateway: $igw_name"

    if igw_id=$(aws ec2 create-internet-gateway \
        --region "$REGION" \
        --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=$igw_name}]" \
        --query 'InternetGateway.InternetGatewayId' \
        --output text)
    then
        echo "$igw_id|$igw_name" >> "$IGW_DB"
        success "Internet Gateway created"
        echo "  ID   : $igw_id"
        echo "  NAME : $igw_name"
    else
        error "Failed to create Internet Gateway"
        return 1
    fi
}


list_igws() {
    check_igw_db || return 1

    header "SAVED INTERNET GATEWAYS"

    nl -w2 -s'|' "$IGW_DB" | while IFS='|' read -r num igw_id igw_name; do
        echo "  $num.  NAME : $igw_name"
        echo "       ID   : $igw_id"
    done
}


select_igw() {
    check_igw_db || return 1

    local count line n
    count=$(wc -l < "$IGW_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$IGW_DB")
        IFS='|' read -r igw_id igw_name <<< "$line"
        info "Auto-selected IGW: $igw_name"
    else
        list_igws
        prompt "Select IGW number: "
        read n
        line=$(sed -n "${n}p" "$IGW_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r igw_id igw_name <<< "$line"
    return 0
}


attach_igw() {
    select_igw || return 1
    select_vpc || return 1

    info "Attaching $igw_name to $vpc_name..."

    if aws ec2 attach-internet-gateway \
        --region "$REGION" \
        --internet-gateway-id "$igw_id" \
        --vpc-id "$vpc_id"
    then
        sed -i "/^$igw_id|/d" "$IGW_ATTACH_DB"
        echo "$igw_id|$igw_name|$vpc_id|$vpc_name" >> "$IGW_ATTACH_DB"
        success "IGW attached"
        return 0
    else
        error "Failed to attach IGW"
        return 1
    fi
}


list_igw_attachments() {
    check_igw_attach_db || return 1

    header "SAVED IGW ATTACHMENTS"

    nl -w2 -s'|' "$IGW_ATTACH_DB" | \
    while IFS='|' read -r num igw_id igw_name vpc_id vpc_name; do
        echo "  $num.  IGW  : $igw_name ($igw_id)"
        echo "       VPC  : $vpc_name ($vpc_id)"
    done
}


detach_igw() {
    select_igw || return 1
    select_vpc || return 1

    info "Detaching $igw_name from $vpc_name..."

    if aws ec2 detach-internet-gateway \
        --region "$REGION" \
        --internet-gateway-id "$igw_id" \
        --vpc-id "$vpc_id"
    then
        sed -i "/^$igw_id|/d" "$IGW_ATTACH_DB"
        success "IGW detached"
        return 0
    else
        error "Failed to detach IGW"
        return 1
    fi
}


delete_igw() {
    check_igw_db || return 1

    local line igw_id igw_name
    line=$(tail -n 1 "$IGW_DB")
    IFS='|' read -r igw_id igw_name <<< "$line"

    info "Deleting $igw_name ($igw_id)..."

    if aws ec2 delete-internet-gateway \
        --region "$REGION" \
        --internet-gateway-id "$igw_id"
    then
        sed -i "/^$igw_id|/d" "$IGW_DB"
        sed -i "/^$igw_id|/d" "$IGW_ATTACH_DB"

        if [ -f "$COUNTER_DIR/igw.count" ]; then
            local cur; cur=$(cat "$COUNTER_DIR/igw.count")
            (( cur > 0 )) && echo $(( cur - 1 )) > "$COUNTER_DIR/igw.count"
        fi

        success "Deleted successfully"
        return 0
    else
        error "Failed to delete IGW"
        return 1
    fi
}


enable_dns() {
    select_vpc || return 1

    local dns_support dns_hostnames

    info "Enabling DNS for $vpc_name..."

    if aws ec2 modify-vpc-attribute \
        --region "$REGION" \
        --vpc-id "$vpc_id" \
        --enable-dns-support '{"Value":true}'
    then
        dns_support="true"
    else
        error "Failed to enable DNS Support"
        return 1
    fi

    if aws ec2 modify-vpc-attribute \
        --region "$REGION" \
        --vpc-id "$vpc_id" \
        --enable-dns-hostnames '{"Value":true}'
    then
        dns_hostnames="true"
    else
        error "Failed to enable DNS Hostnames"
        return 1
    fi

    sed -i "/^$vpc_id|/d" "$DNS_DB"
    echo "$vpc_id|$vpc_name|$dns_support|$dns_hostnames" >> "$DNS_DB"
    success "DNS enabled (support: $dns_support, hostnames: $dns_hostnames)"
}


disable_dns() {
    select_vpc || return 1

    info "Disabling DNS for $vpc_name..."

    aws ec2 modify-vpc-attribute \
        --region "$REGION" \
        --vpc-id "$vpc_id" \
        --enable-dns-support '{"Value":false}' || { error "Failed to disable DNS Support"; return 1; }

    aws ec2 modify-vpc-attribute \
        --region "$REGION" \
        --vpc-id "$vpc_id" \
        --enable-dns-hostnames '{"Value":false}' || { error "Failed to disable DNS Hostnames"; return 1; }

    sed -i "/^$vpc_id|/d" "$DNS_DB"
    success "DNS disabled"
}


list_dns() {
    check_dns_db || return 1

    header "DNS STATUS"

    nl -w2 -s'|' "$DNS_DB" | while IFS='|' read -r num vpc_id vpc_name dns_support dns_hostnames; do
        echo "  $num.  VPC       : $vpc_name ($vpc_id)"
        echo "       SUPPORT   : $dns_support"
        echo "       HOSTNAMES : $dns_hostnames"
    done
}


detach_all_igws() {
    check_igw_attach_db || return 0

    info "Detaching ALL Internet Gateways..."

    local failed=0 detached=0 error_msg

    while IFS='|' read -r igw_id igw_name vpc_id vpc_name; do
        info "Detaching $igw_name from $vpc_name"

        if error_msg=$(aws ec2 detach-internet-gateway \
            --region "$REGION" \
            --internet-gateway-id "$igw_id" \
            --vpc-id "$vpc_id" 2>&1)
        then
            success "  Detached: $igw_name"
            sed -i "/^$igw_id|/d" "$IGW_ATTACH_DB"
            (( detached++ ))
        else
            warn "  Failed to detach: $igw_name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$IGW_ATTACH_DB")

    if (( failed == 0 )); then
        success "All $detached IGW attachment(s) detached"
        return 0
    else
        warn "$failed failed, $detached detached"
        return 1
    fi
}


delete_all_igws() {
    check_igw_db || return 0

    info "Deleting ALL Internet Gateways..."

    local failed=0 deleted=0 error_msg

    while IFS='|' read -r igw_id igw_name; do
        info "Deleting IGW: $igw_name ($igw_id)"

        if error_msg=$(aws ec2 delete-internet-gateway \
            --region "$REGION" \
            --internet-gateway-id "$igw_id" 2>&1)
        then
            success "  Deleted: $igw_name"
            sed -i "/^$igw_id|/d" "$IGW_DB"
            sed -i "/^$igw_id|/d" "$IGW_ATTACH_DB"
            (( deleted++ ))
        else
            warn "  Failed to delete: $igw_name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$IGW_DB")

    if (( failed == 0 )); then
        success "All $deleted IGW(s) deleted"
        rm -f "$COUNTER_DIR/igw.count"
        return 0
    else
        warn "$failed failed, $deleted deleted"
        return 1
    fi
}
