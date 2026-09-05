#!/bin/bash

# route_tables.sh
#
# Functions:
#   create_route_table      — create a route table in a VPC
#   list_route_tables       — display all locally tracked route tables
#   select_route_table      — auto-select or prompt
#   create_route            — add a route (destination → IGW)
#   list_routes             — display all tracked routes
#   select_route            — auto-select or prompt
#   associate_route_table   — pair route tables with subnets (positional)
#   list_associations       — display all tracked associations
#   select_association      — auto-select or prompt
#   disassociate_route_table
#   delete_route
#   delete_route_table
#   delete_all_routes       — (no prompts)
#   delete_all_route_tables — (no prompts)
#   delete_all_associations — (no prompts)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/dns_igw.sh"


create_route_table() {
    select_vpc || return 1

    local rt_name rt_id
    rt_name=$(next_name RT_NAME rtb)

    info "Creating Route Table: $rt_name..."

    if rt_id=$(aws ec2 create-route-table \
        --region "$REGION" \
        --vpc-id "$vpc_id" \
        --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$rt_name}]" \
        --query 'RouteTable.RouteTableId' \
        --output text)
    then
        echo "$rt_id|$rt_name|$vpc_id" >> "$ROUTE_TABLE_DB"
        success "Route Table created"
        echo "  ID   : $rt_id"
        echo "  NAME : $rt_name"
        echo "  VPC  : $vpc_id"
    else
        error "Failed to create Route Table"
        return 1
    fi
}


list_route_tables() {
    check_route_db || return 1

    header "SAVED ROUTE TABLES"

    nl -w2 -s'|' "$ROUTE_TABLE_DB" | while IFS='|' read -r num rt_id rt_name vpc_id; do
        echo "  $num.  NAME : $rt_name"
        echo "       ID   : $rt_id"
        echo "       VPC  : $vpc_id"
    done
}


select_route_table() {
    check_route_db || return 1

    local count line n
    count=$(wc -l < "$ROUTE_TABLE_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$ROUTE_TABLE_DB")
        IFS='|' read -r rt_id rt_name vpc_id <<< "$line"
        info "Auto-selected Route Table: $rt_name"
    else
        list_route_tables
        prompt "Select Route Table number: "
        read n
        line=$(sed -n "${n}p" "$ROUTE_TABLE_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r rt_id rt_name vpc_id <<< "$line"
    return 0
}


create_route() {
    select_route_table || return 1
    select_igw || return 1

    info "Creating route: $cidr → $igw_name in $rt_name..."

    if aws ec2 create-route \
        --region "$REGION" \
        --route-table-id "$rt_id" \
        --destination-cidr-block "$cidr" \
        --gateway-id "$igw_id"
    then
        echo "$rt_id|$rt_name|$cidr|$igw_id|active" >> "$ROUTES_DB"
        success "Route created"
        echo "  TABLE       : $rt_name"
        echo "  DESTINATION : $cidr"
        echo "  GATEWAY     : $igw_name"
        return 0
    else
        error "Failed to create route"
        return 1
    fi
}


list_routes() {
    check_routes_inventory || return 1

    header "ROUTES"

    nl -w2 -s'|' "$ROUTES_DB" | while IFS='|' read -r num rt_id rt_name destination gateway state; do
        echo "  $num.  TABLE       : $rt_name ($rt_id)"
        echo "       DESTINATION : $destination"
        echo "       GATEWAY     : $gateway"
        echo "       STATE       : $state"
    done
}


select_route() {
    check_routes_inventory || return 1

    local count line n
    count=$(wc -l < "$ROUTES_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$ROUTES_DB")
        IFS='|' read -r rt_id rt_name destination_cidr gateway_id state <<< "$line"
        info "Auto-selected Route: $destination_cidr → $gateway_id"
    else
        list_routes
        prompt "Select Route number: "
        read n
        line=$(sed -n "${n}p" "$ROUTES_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r rt_id rt_name destination_cidr gateway_id state <<< "$line"
    return 0
}


associate_route_table() {
    check_route_db  || return 1
    check_subnet_db || return 1

    local i=1 paired=0
    local rt_count subnet_count
    rt_count=$(wc -l < "$ROUTE_TABLE_DB")
    subnet_count=$(wc -l < "$SUBNET_DB")
    local max=$(( rt_count < subnet_count ? rt_count : subnet_count ))

    while [ "$i" -le "$max" ]; do
        local rt_line subnet_line
        local rt_id rt_name vpc_id
        local subnet_id subnet_name subnet_type subnet_vpc subnet_octet
        local association_id

        rt_line=$(sed -n "${i}p" "$ROUTE_TABLE_DB")
        subnet_line=$(sed -n "${i}p" "$SUBNET_DB")

        IFS='|' read -r rt_id rt_name vpc_id <<< "$rt_line"
        IFS='|' read -r subnet_id subnet_name subnet_type subnet_vpc subnet_octet <<< "$subnet_line"

        if grep -q "^[^|]*|$rt_id|[^|]*|$subnet_id|" "$ASSOC_DB" 2>/dev/null; then
            info "Already associated: $rt_name → $subnet_name, skipping"
            (( i++ ))
            continue
        fi

        info "Associating $rt_name → $subnet_name..."

        if association_id=$(aws ec2 associate-route-table \
            --region "$REGION" \
            --route-table-id "$rt_id" \
            --subnet-id "$subnet_id" \
            --query 'AssociationId' \
            --output text)
        then
            echo "$association_id|$rt_id|$rt_name|$subnet_id|False" >> "$ASSOC_DB"
            success "Associated: $rt_name → $subnet_name"
            echo "  ASSOCIATION ID : $association_id"
            (( paired++ ))
        else
            error "Failed: $rt_name → $subnet_name"
            return 1
        fi

        (( i++ ))
    done

    [ "$paired" -eq 0 ] && info "Nothing new to associate"
    return 0
}


list_associations() {
    check_assoc_db || return 1

    header "ROUTE TABLE ASSOCIATIONS"

    nl -w2 -s'|' "$ASSOC_DB" | while IFS='|' read -r num assoc_id rt_id rt_name subnet_id main; do
        echo "  $num.  TABLE       : $rt_name ($rt_id)"
        echo "       SUBNET      : $subnet_id"
        echo "       ASSOC ID    : $assoc_id"
        echo "       MAIN        : $main"
        echo
    done
}


select_association() {
    check_assoc_db || return 1

    local count line n
    count=$(wc -l < "$ASSOC_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$ASSOC_DB")
        IFS='|' read -r association_id rt_id rt_name subnet_id main <<< "$line"
        info "Auto-selected Association: $rt_name → $subnet_id"
    else
        list_associations
        prompt "Select Association number: "
        read n
        line=$(sed -n "${n}p" "$ASSOC_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r association_id rt_id rt_name subnet_id main <<< "$line"
    return 0
}


disassociate_route_table() {
    select_association || return 1

    info "Disassociating $rt_name from subnet $subnet_id..."

    if aws ec2 disassociate-route-table \
        --region "$REGION" \
        --association-id "$association_id"
    then
        sed -i "/^$association_id|/d" "$ASSOC_DB"
        success "Disassociated"
        return 0
    else
        error "Failed to disassociate Route Table"
        return 1
    fi
}


delete_route() {
    select_route || return 1

    info "Deleting route $destination_cidr from $rt_name..."

    if aws ec2 delete-route \
        --region "$REGION" \
        --route-table-id "$rt_id" \
        --destination-cidr-block "$destination_cidr"
    then
        grep -Fv "$rt_id|$rt_name|$destination_cidr|$gateway_id|$state" \
            "$ROUTES_DB" > "$ROUTES_DB.tmp"
        mv "$ROUTES_DB.tmp" "$ROUTES_DB"
        success "Route deleted"
        return 0
    else
        error "Failed to delete route"
        return 1
    fi
}


delete_route_table() {
    check_route_db || return 1

    local line rt_id rt_name vpc_id
    line=$(tail -n 1 "$ROUTE_TABLE_DB")
    IFS='|' read -r rt_id rt_name vpc_id <<< "$line"

    info "Deleting $rt_name ($rt_id)..."

    if aws ec2 delete-route-table \
        --region "$REGION" \
        --route-table-id "$rt_id"
    then
        sed -i "/^$rt_id|/d" "$ROUTE_TABLE_DB"
        sed -i "/^$rt_id|/d" "$ROUTES_DB"
        sed -i "/^$rt_id|/d" "$ASSOC_DB"

        if [ -f "$COUNTER_DIR/rtb.count" ]; then
            local cur; cur=$(cat "$COUNTER_DIR/rtb.count")
            (( cur > 0 )) && echo $(( cur - 1 )) > "$COUNTER_DIR/rtb.count"
        fi

        success "Route Table deleted"
        return 0
    else
        error "Failed to delete Route Table"
        return 1
    fi
}


delete_all_route_tables() {
    check_route_db || return 0

    info "Deleting ALL route tables..."

    local failed=0 deleted=0 error_msg

    while IFS='|' read -r rt_id rt_name vpc_id; do
        info "Deleting: $rt_name ($rt_id)"

        if error_msg=$(aws ec2 delete-route-table \
            --region "$REGION" \
            --route-table-id "$rt_id" 2>&1)
        then
            success "  Deleted: $rt_name"
            sed -i "/^$rt_id|/d" "$ROUTE_TABLE_DB"
            sed -i "/^$rt_id|/d" "$ROUTES_DB"
            sed -i "/|$rt_id|/d" "$ASSOC_DB"
            (( deleted++ ))
        else
            warn "  Failed: $rt_name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$ROUTE_TABLE_DB")

    if (( failed == 0 )); then
        success "All $deleted route table(s) deleted"
        rm -f "$COUNTER_DIR/rtb.count"
        return 0
    else
        warn "$failed failed, $deleted deleted"
        return 1
    fi
}


delete_all_associations() {
    check_assoc_db || return 0

    info "Disassociating ALL route tables..."

    local failed=0 deleted=0 error_msg

    while IFS='|' read -r association_id rt_id rt_name subnet_id main; do
        info "Removing: $rt_name → $subnet_id"

        if error_msg=$(aws ec2 disassociate-route-table \
            --region "$REGION" \
            --association-id "$association_id" 2>&1)
        then
            success "  Removed: $association_id"
            sed -i "/^$association_id|/d" "$ASSOC_DB"
            (( deleted++ ))
        else
            warn "  Failed: $association_id"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$ASSOC_DB")

    if (( failed == 0 )); then
        success "All $deleted association(s) removed"
        return 0
    else
        warn "$failed failed, $deleted removed"
        return 1
    fi
}


delete_all_routes() {
    check_routes_inventory || return 0

    info "Deleting ALL routes..."

    local failed=0 deleted=0 error_msg

    while IFS='|' read -r rt_id rt_name destination_cidr gateway_id state; do
        info "Deleting route: $destination_cidr → $gateway_id"

        if error_msg=$(aws ec2 delete-route \
            --region "$REGION" \
            --route-table-id "$rt_id" \
            --destination-cidr-block "$destination_cidr" 2>&1)
        then
            success "  Deleted: $destination_cidr"
            grep -Fv "$rt_id|$rt_name|$destination_cidr|$gateway_id|$state" \
                "$ROUTES_DB" > "$ROUTES_DB.tmp"
            mv "$ROUTES_DB.tmp" "$ROUTES_DB"
            (( deleted++ ))
        else
            warn "  Failed: $destination_cidr"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$ROUTES_DB")

    if (( failed == 0 )); then
        success "All $deleted route(s) deleted"
        return 0
    else
        warn "$failed failed, $deleted deleted"
        return 1
    fi
}
