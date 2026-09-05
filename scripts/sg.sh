#!/bin/bash

# sg.sh
#
# Functions:
#   create_security_group   — create a generic SG (interactive)
#   list_security_groups
#   select_security_group
#   delete_security_group
#   authorize_ingress       — add an ingress rule (CIDR or SG reference)
#   revoke_ingress
#   list_rules
#   create_bastion_sg       — predefined Bastion SG (SSH from current IP)
#   create_webserver_sg     — predefined WebServer SG (from Bastion SG)
#   create_database_sg      — predefined Database SG (from WebServer SG)
#   delete_all_rules        — (no prompts)
#   delete_all_sgs          — reverse order (DB → Web → Bastion), no prompts

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/route_tables.sh"


create_security_group() {
    select_vpc || return 1

    local sg_name sg_description sg_id

    prompt "Enter Security Group name: "
    read sg_name
    prompt "Enter description: "
    read sg_description

    info "Creating Security Group: $sg_name..."

    if sg_id=$(aws ec2 create-security-group \
        --region "$REGION" \
        --group-name "$sg_name" \
        --description "$sg_description" \
        --vpc-id "$vpc_id" \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$sg_name}]" \
        --query 'GroupId' \
        --output text)
    then
        echo "$sg_id|$sg_name|$sg_description|$vpc_id" >> "$SG_DB"
        success "Security Group created"
        echo "  ID   : $sg_id"
        echo "  NAME : $sg_name"
        echo "  VPC  : $vpc_id"
    else
        error "Failed to create Security Group"
        return 1
    fi
}


list_security_groups() {
    check_sg_db || return 1

    header "SAVED SECURITY GROUPS"

    nl -w2 -s'|' "$SG_DB" | while IFS='|' read -r num sg_id sg_name sg_description vpc_id; do
        echo "  $num.  NAME : $sg_name"
        echo "       ID   : $sg_id"
        echo "       VPC  : $vpc_id"
        echo "       DESC : $sg_description"
        echo
    done
}


select_security_group() {
    check_sg_db || return 1

    local count line n
    count=$(wc -l < "$SG_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$SG_DB")
        IFS='|' read -r sg_id sg_name sg_description vpc_id <<< "$line"
        info "Auto-selected Security Group: $sg_name"
    else
        list_security_groups
        prompt "Select Security Group number: "
        read n
        line=$(sed -n "${n}p" "$SG_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r sg_id sg_name sg_description vpc_id <<< "$line"
    return 0
}


authorize_ingress() {
    select_security_group || return 1

    echo "Rule type:"
    echo "  1) CIDR (IP range)"
    echo "  2) Security Group reference"
    prompt "Choose (1/2): "
    read rule_type

    local protocol port
    prompt "Protocol (tcp/udp): "
    read protocol
    prompt "Port: "
    read port

    if [ "$rule_type" = "1" ]; then
        local cidr
        prompt "CIDR block (e.g. 0.0.0.0/0 or your-ip/32): "
        read cidr

        if aws ec2 authorize-security-group-ingress \
            --region "$REGION" \
            --group-id "$sg_id" \
            --protocol "$protocol" \
            --port "$port" \
            --cidr "$cidr" >/dev/null 2>&1
        then
            echo "$sg_id|$sg_name|$protocol|$port|$cidr|(none)" >> "$SG_RULES_DB"
            success "Rule added (CIDR: $cidr)"
        else
            error "Failed to add rule"
            return 1
        fi
    else
        local src_sg_id
        prompt "Source Security Group ID: "
        read src_sg_id

        if aws ec2 authorize-security-group-ingress \
            --region "$REGION" \
            --group-id "$sg_id" \
            --protocol "$protocol" \
            --port "$port" \
            --source-group "$src_sg_id" >/dev/null 2>&1
        then
            echo "$sg_id|$sg_name|$protocol|$port|(none)|$src_sg_id" >> "$SG_RULES_DB"
            success "Rule added (source SG: $src_sg_id)"
        else
            error "Failed to add rule"
            return 1
        fi
    fi
}


list_rules() {
    check_sg_rules_db || return 1

    header "SG RULES"

    nl -w2 -s'|' "$SG_RULES_DB" | while IFS='|' read -r num sg_id sg_name protocol port cidr src_sg; do
        echo "  $num.  SG       : $sg_name ($sg_id)"
        echo "       RULE     : $protocol/$port"
        [ "$cidr"   != "(none)" ] && echo "       CIDR     : $cidr"
        [ "$src_sg" != "(none)" ] && echo "       SOURCE SG: $src_sg"
        echo
    done
}


revoke_ingress() {
    list_rules || return 1

    local n line
    prompt "Select rule number to revoke: "
    read n
    line=$(sed -n "${n}p" "$SG_RULES_DB")

    [ -z "$line" ] && { error "Invalid selection"; return 1; }

    local sg_id sg_name protocol port cidr src_sg
    IFS='|' read -r sg_id sg_name protocol port cidr src_sg <<< "$line"

    info "Revoking rule from $sg_name..."

    if [ "$cidr" != "(none)" ]; then
        aws ec2 revoke-security-group-ingress \
            --region "$REGION" \
            --group-id "$sg_id" \
            --protocol "$protocol" \
            --port "$port" \
            --cidr "$cidr" >/dev/null 2>&1
    else
        aws ec2 revoke-security-group-ingress \
            --region "$REGION" \
            --group-id "$sg_id" \
            --protocol "$protocol" \
            --port "$port" \
            --source-group "$src_sg" >/dev/null 2>&1
    fi

    if [ $? -eq 0 ]; then
        sed -i "${n}d" "$SG_RULES_DB"
        success "Rule revoked"
    else
        error "Failed to revoke rule"
        return 1
    fi
}


delete_security_group() {
    select_security_group || return 1

    info "Deleting $sg_name ($sg_id)..."

    if aws ec2 delete-security-group \
        --region "$REGION" \
        --group-id "$sg_id" >/dev/null 2>&1
    then
        sed -i "/^$sg_id|/d" "$SG_DB"
        sed -i "/^$sg_id|/d" "$SG_RULES_DB"
        success "Security Group deleted"
        return 0
    else
        error "Failed to delete Security Group"
        return 1
    fi
}


# ---------------------------------------------------------------------------
# Predefined security group setups
# ---------------------------------------------------------------------------

create_bastion_sg() {
    select_vpc || return 1

    local sg_name sg_id my_ip
    sg_name="${BASTION_SG_NAME}"

    info "Creating Bastion Security Group: $sg_name..."

    if sg_id=$(aws ec2 create-security-group \
        --region "$REGION" \
        --group-name "$sg_name" \
        --description "Bastion host — SSH from operator IP only" \
        --vpc-id "$vpc_id" \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$sg_name}]" \
        --query 'GroupId' \
        --output text)
    then
        echo "$sg_id|$sg_name|Bastion host SG|$vpc_id" >> "$SG_DB"
    else
        error "Failed to create Bastion SG"
        return 1
    fi

    my_ip="$(curl -s4 https://checkip.amazonaws.com)/32"

    if aws ec2 authorize-security-group-ingress \
        --region "$REGION" \
        --group-id "$sg_id" \
        --protocol tcp \
        --port 22 \
        --cidr "$my_ip" >/dev/null 2>&1
    then
        echo "$sg_id|$sg_name|tcp|22|$my_ip|(none)" >> "$SG_RULES_DB"
    fi

    success "Bastion Security Group created"
    echo "  ID   : $sg_id"
    echo "  NAME : $sg_name"
    echo "  SSH allowed from: $my_ip"
}


create_webserver_sg() {
    select_vpc || return 1

    local bastion_sg_id bastion_sg_name line sg_name sg_id

    line=$(awk -F'|' -v name="$BASTION_SG_NAME" '$2==name {print; exit}' "$SG_DB")

    [ -z "$line" ] && { error "Bastion Security Group not found — create it first"; return 1; }

    IFS='|' read -r bastion_sg_id bastion_sg_name _ <<< "$line"
    info "Using Bastion SG: $bastion_sg_name ($bastion_sg_id)"

    sg_name="${WEBSERVER_SG_NAME}"

    info "Creating WebServer Security Group: $sg_name..."

    if sg_id=$(aws ec2 create-security-group \
        --region "$REGION" \
        --group-name "$sg_name" \
        --description "WebServer — SSH and HTTP from Bastion SG only" \
        --vpc-id "$vpc_id" \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$sg_name}]" \
        --query 'GroupId' \
        --output text)
    then
        echo "$sg_id|$sg_name|WebServer SG|$vpc_id" >> "$SG_DB"
    else
        error "Failed to create WebServer SG"
        return 1
    fi

    aws ec2 authorize-security-group-ingress \
        --region "$REGION" \
        --group-id "$sg_id" \
        --protocol tcp --port 22 \
        --source-group "$bastion_sg_id" >/dev/null 2>&1 &&
        echo "$sg_id|$sg_name|tcp|22|(none)|$bastion_sg_id" >> "$SG_RULES_DB"

    aws ec2 authorize-security-group-ingress \
        --region "$REGION" \
        --group-id "$sg_id" \
        --protocol tcp --port 80 \
        --cidr 0.0.0.0/0 >/dev/null 2>&1 &&
        echo "$sg_id|$sg_name|tcp|80|0.0.0.0/0|(none)" >> "$SG_RULES_DB"

    success "WebServer Security Group created"
    echo "  ID   : $sg_id"
    echo "  NAME : $sg_name"
}


create_database_sg() {
    select_vpc || return 1

    local webserver_sg_id webserver_sg_name line sg_name sg_id

    line=$(awk -F'|' -v name="$WEBSERVER_SG_NAME" '$2==name {print; exit}' "$SG_DB")

    [ -z "$line" ] && { error "WebServer Security Group not found — create it first"; return 1; }

    IFS='|' read -r webserver_sg_id webserver_sg_name _ <<< "$line"
    info "Using WebServer SG: $webserver_sg_name ($webserver_sg_id)"

    sg_name="${DATABASE_SG_NAME}"

    info "Creating Database Security Group: $sg_name..."

    if sg_id=$(aws ec2 create-security-group \
        --region "$REGION" \
        --group-name "$sg_name" \
        --description "Database — PostgreSQL from WebServer SG only" \
        --vpc-id "$vpc_id" \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$sg_name}]" \
        --query 'GroupId' \
        --output text)
    then
        echo "$sg_id|$sg_name|Database SG|$vpc_id" >> "$SG_DB"
    else
        error "Failed to create Database SG"
        return 1
    fi

    aws ec2 authorize-security-group-ingress \
        --region "$REGION" \
        --group-id "$sg_id" \
        --protocol tcp --port 5432 \
        --source-group "$webserver_sg_id" >/dev/null 2>&1 &&
        echo "$sg_id|$sg_name|tcp|5432|(none)|$webserver_sg_id" >> "$SG_RULES_DB"

    success "Database Security Group created"
    echo "  ID   : $sg_id"
    echo "  NAME : $sg_name"
}


delete_all_sgs() {
    check_sg_db || return 0

    info "Deleting ALL Security Groups (reverse order)..."

    local failed=0 deleted=0 error_msg

    # Reverse order: Database → WebServer → Bastion
    while IFS='|' read -r sg_id sg_name rest; do
        info "Deleting: $sg_name ($sg_id)"

        if error_msg=$(aws ec2 delete-security-group \
            --region "$REGION" \
            --group-id "$sg_id" 2>&1)
        then
            success "  Deleted: $sg_name"
            sed -i "/^$sg_id|/d" "$SG_DB"
            sed -i "/^$sg_id|/d" "$SG_RULES_DB"
            (( deleted++ ))
        else
            warn "  Failed to delete: $sg_name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(tac "$SG_DB")

    if (( failed == 0 )); then
        success "All $deleted Security Group(s) deleted"
        return 0
    else
        warn "$failed failed, $deleted deleted"
        return 1
    fi
}


delete_all_rules() {
    check_sg_rules_db || return 0

    info "Revoking ALL Security Group rules..."

    local failed=0 deleted=0 error_msg rule

    while IFS='|' read -r sg_id sg_name protocol port cidr src_sg; do
        info "Processing: $sg_name ($sg_id) — $protocol/$port"

        rule="$sg_id|$sg_name|$protocol|$port|$cidr|$src_sg"

        if [ "$cidr" != "(none)" ]; then
            if [ "$protocol" = "-1" ]; then
                error_msg=$(aws ec2 revoke-security-group-ingress \
                    --region "$REGION" \
                    --group-id "$sg_id" \
                    --protocol -1 \
                    --cidr "$cidr" 2>&1)
            else
                error_msg=$(aws ec2 revoke-security-group-ingress \
                    --region "$REGION" \
                    --group-id "$sg_id" \
                    --protocol "$protocol" \
                    --port "$port" \
                    --cidr "$cidr" 2>&1)
            fi
        else
            error_msg=$(aws ec2 revoke-security-group-ingress \
                --region "$REGION" \
                --group-id "$sg_id" \
                --protocol "$protocol" \
                --port "$port" \
                --source-group "$src_sg" 2>&1)
        fi

        local rc=$?

        if (( rc == 0 )); then
            success "  Revoked: $protocol/$port"
        elif grep -q "InvalidPermission.NotFound" <<< "$error_msg"; then
            warn "  Already absent: $protocol/$port"
        else
            warn "  Failed: $protocol/$port"
            warn "$error_msg"
            (( failed++ ))
            continue
        fi

        grep -vF "$rule" "$SG_RULES_DB" > "${SG_RULES_DB}.tmp" &&
            mv "${SG_RULES_DB}.tmp" "$SG_RULES_DB"

        (( deleted++ ))
    done < <(cat "$SG_RULES_DB")

    if (( failed == 0 )); then
        success "All $deleted rule(s) revoked"
        return 0
    else
        warn "$failed failed, $deleted revoked"
        return 1
    fi
}
