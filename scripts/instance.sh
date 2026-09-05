#!/bin/bash

# instance.sh
#
# Functions:
#   create_key_pair             — create RSA key pair and save locally
#   check_key_pair              — verify key pair exists in AWS
#   get_or_create_key_pair      — reuse existing key or create new
#   get_or_fetch_ami            — use cached AMI or fetch latest Amazon Linux 2
#   launch_instance             — generic EC2 launch (name, subnet, SG, public IP flag)
#   launch_bastion              — launch Bastion in public subnet
#   launch_webserver            — launch WebServer in private subnet
#   list_instances              — display all tracked instances with live state
#   select_instance             — auto-select or prompt
#   stop_instance / start_instance / delete_instance
#   start_all_instances / stop_all_instances / delete_all_instances
#   enable_nat_instance         — idempotent NAT configuration via Bastion
#   ssh_bastion                 — one-command SSH with automatic SG IP refresh
#   ssh_webserver               — jump through Bastion to WebServer
#   refresh_bastion_access_in_sg — update SG with current public IP
#   update_bastion_ip_in_local_ssh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/sg.sh"


# ---------------------------------------------------------------------------
# Key pair management
# ---------------------------------------------------------------------------

check_key_pair() {
    aws ec2 describe-key-pairs \
        --region "$REGION" \
        --key-names "$KEY_NAME" &>/dev/null
}

create_key_pair() {
    info "Creating key pair: $KEY_NAME..."

    if aws ec2 create-key-pair \
        --region "$REGION" \
        --key-name "$KEY_NAME" \
        --key-type rsa \
        --key-format pem \
        --query 'KeyMaterial' \
        --output text > "$KEY_PATH"
    then
        chmod 400 "$KEY_PATH"
        success "Key pair created: $KEY_PATH"
        return 0
    else
        rm -f "$KEY_PATH"
        error "Failed to create key pair"
        return 1
    fi
}

check_key_permissions() {
    [ -f "$KEY_PATH" ] && [ "$(stat -c %a "$KEY_PATH" 2>/dev/null)" = "400" ]
}

get_or_create_key_pair() {
    if check_key_pair; then
        [ ! -f "$KEY_PATH" ] && {
            error "Key pair exists in AWS but local PEM is missing"
            error "Delete the key pair in AWS console or restore the PEM"
            return 1
        }
        check_key_permissions || { warn "Fixing key permissions..."; chmod 400 "$KEY_PATH"; }
        success "Using existing key pair"
        return 0
    fi
    create_key_pair
}


# ---------------------------------------------------------------------------
# AMI management
# ---------------------------------------------------------------------------

get_ami_id() {
    local ami_name="${1:-$DEFAULT_AMI_NAME}"
    aws ec2 describe-images \
        --region "$REGION" \
        --owners amazon \
        --filters "Name=name,Values=$ami_name" \
        --query 'Images | sort_by(@, &CreationDate) | [-1].ImageId' \
        --output text
}

fetch_and_cache_ami() {
    info "Fetching latest Amazon Linux 2 AMI..."
    local ami_id
    ami_id=$(get_ami_id)
    if [ -z "$ami_id" ] || [ "$ami_id" = "None" ]; then
        error "Failed to fetch AMI"
        return 1
    fi
    echo "$ami_id" > "$AMI_DB"
    success "AMI cached: $ami_id"
}

get_or_fetch_ami() {
    if [ -s "$AMI_DB" ]; then
        ami_id=$(cat "$AMI_DB")
        info "Using cached AMI: $ami_id"
        return 0
    fi
    fetch_and_cache_ami || return 1
}


# ---------------------------------------------------------------------------
# Instance launch
# ---------------------------------------------------------------------------

launch_instance() {
    local name="$1"
    local subnet_id="$2"
    local sg_id="$3"
    local assign_public_ip="${4:-false}"
    local associate_public_ip_flag=""
    local instance_id

    [ -z "$name" ]      && { error "Instance name required"; return 1; }
    [ -z "$subnet_id" ] && { error "Subnet ID required"; return 1; }
    [ -z "$sg_id" ]     && { error "Security Group ID required"; return 1; }

    get_or_create_key_pair || return 1
    get_or_fetch_ami        || return 1

    [ "$assign_public_ip" = "true" ] &&
        associate_public_ip_flag="--associate-public-ip-address"

    info "Launching $name..."

    if instance_id=$(aws ec2 run-instances \
        --region "$REGION" \
        --image-id "$ami_id" \
        --instance-type "$DEFAULT_INSTANCE_TYPE" \
        --key-name "$KEY_NAME" \
        --subnet-id "$subnet_id" \
        --security-group-ids "$sg_id" \
        $associate_public_ip_flag \
        --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$name}]" \
        --query 'Instances[0].InstanceId' \
        --output text)
    then
        echo "$instance_id|$name|$subnet_id|$sg_id|running" >> "$EC2_DB"
        success "Instance launched: $name ($instance_id)"
        return 0
    else
        error "Failed to launch $name"
        return 1
    fi
}


launch_bastion() {
    local subnet_id sg_id

    subnet_id=$(awk -F'|' '$3=="public"{print $1; exit}' "$SUBNET_DB")
    sg_id=$(awk -F'|' -v name="$BASTION_SG_NAME" '$2==name{print $1; exit}' "$SG_DB")

    [ -z "$subnet_id" ] && { error "Public subnet not found"; return 1; }
    [ -z "$sg_id" ]     && { error "Bastion SG not found"; return 1; }

    launch_instance "$BASTION_NAME" "$subnet_id" "$sg_id" "true"
}


launch_webserver() {
    local subnet_id sg_id

    subnet_id=$(awk -F'|' '$3=="private"{print $1; exit}' "$SUBNET_DB")
    sg_id=$(awk -F'|' -v name="$WEBSERVER_SG_NAME" '$2==name{print $1; exit}' "$SG_DB")

    [ -z "$subnet_id" ] && { error "Private subnet not found"; return 1; }
    [ -z "$sg_id" ]     && { error "WebServer SG not found"; return 1; }

    launch_instance "$WEBSERVER_NAME" "$subnet_id" "$sg_id" "false"
}


# ---------------------------------------------------------------------------
# Instance lifecycle
# ---------------------------------------------------------------------------

list_instances() {
    check_ec2_db || return 1

    header "SAVED EC2 INSTANCES"

    nl -w2 -s'|' "$EC2_DB" | while IFS='|' read -r num instance_id name subnet_id sg_id state; do
        read real_state public_ip private_ip <<< "$(
            aws ec2 describe-instances \
                --region "$REGION" \
                --instance-ids "$instance_id" \
                --query 'Reservations[0].Instances[0].[State.Name,PublicIpAddress,PrivateIpAddress]' \
                --output text 2>/dev/null
        )"
        echo "  $num.  NAME       : $name"
        echo "       ID         : $instance_id"
        echo "       STATE      : ${real_state:-unknown}"
        echo "       PUBLIC IP  : ${public_ip:-None}"
        echo "       PRIVATE IP : ${private_ip:-None}"
        echo
    done
}


select_instance() {
    check_ec2_db || return 1

    local count line n
    count=$(wc -l < "$EC2_DB")

    if [ "$count" -eq 1 ]; then
        line=$(head -n 1 "$EC2_DB")
        IFS='|' read -r instance_id name subnet_id sg_id state <<< "$line"
        info "Auto-selected Instance: $name"
    else
        list_instances
        prompt "Select Instance number: "
        read n
        line=$(sed -n "${n}p" "$EC2_DB")
    fi

    [ -z "$line" ] && { error "Invalid selection"; return 1; }
    IFS='|' read -r instance_id name subnet_id sg_id state <<< "$line"
    return 0
}


stop_instance() {
    select_instance || return 1
    info "Stopping $name ($instance_id)..."
    aws ec2 stop-instances --region "$REGION" --instance-ids "$instance_id" >/dev/null 2>&1 &&
        sed -i "/^$instance_id|/ s/|$state$/|stopping/" "$EC2_DB" &&
        success "Stopping: $name"
}

start_instance() {
    select_instance || return 1
    info "Starting $name ($instance_id)..."
    aws ec2 start-instances --region "$REGION" --instance-ids "$instance_id" >/dev/null 2>&1 &&
        sed -i "/^$instance_id|/ s/|$state$/|running/" "$EC2_DB" &&
        success "Starting: $name"
}

delete_instance() {
    select_instance || return 1
    info "Terminating $name ($instance_id)..."
    aws ec2 terminate-instances --region "$REGION" --instance-ids "$instance_id" >/dev/null 2>&1 &&
        sed -i "/^$instance_id|/d" "$EC2_DB" &&
        success "Terminated: $name"
}


stop_all_instances() {
    check_ec2_db || return 0
    info "Stopping all EC2 instances..."
    local failed=0 stopped=0 error_msg

    while IFS='|' read -r instance_id name subnet_id sg_id state; do
        if error_msg=$(aws ec2 stop-instances \
            --region "$REGION" \
            --instance-ids "$instance_id" 2>&1 >/dev/null)
        then
            sed -i "/^$instance_id|/ s/|[^|]*$/|stopped/" "$EC2_DB"
            success "  Stopped: $name"
            (( stopped++ ))
        else
            warn "  Failed to stop: $name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$EC2_DB")

    (( failed == 0 )) && success "All $stopped instance(s) stopped" && return 0
    warn "$failed failed, $stopped stopped"
    return 1
}


start_all_instances() {
    check_ec2_db || return 0
    info "Starting all EC2 instances..."
    local failed=0 started=0 error_msg

    while IFS='|' read -r instance_id name subnet_id sg_id state; do
        if error_msg=$(aws ec2 start-instances \
            --region "$REGION" \
            --instance-ids "$instance_id" 2>&1 >/dev/null)
        then
            sed -i "/^$instance_id|/ s/|[^|]*$/|running/" "$EC2_DB"
            success "  Started: $name"
            (( started++ ))
        else
            warn "  Failed to start: $name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$EC2_DB")

    (( failed == 0 )) && success "All $started instance(s) started" && return 0
    warn "$failed failed, $started started"
    return 1
}


delete_all_instances() {
    check_ec2_db || return 0
    info "Terminating all EC2 instances..."

    local failed=0 deleted=0 error_msg
    local terminated_ids=()

    while IFS='|' read -r instance_id name subnet_id sg_id state; do
        info "Terminating $name ($instance_id)..."
        if error_msg=$(aws ec2 terminate-instances \
            --region "$REGION" \
            --instance-ids "$instance_id" 2>&1 >/dev/null)
        then
            sed -i "/^$instance_id|/d" "$EC2_DB"
            success "  Terminated: $name"
            terminated_ids+=("$instance_id")
            (( deleted++ ))
        else
            warn "  Failed: $name"
            warn "$error_msg"
            (( failed++ ))
        fi
    done < <(cat "$EC2_DB")

    if (( failed > 0 )); then
        warn "$failed failed, $deleted terminated"
        return 1
    fi

    success "All $deleted instance(s) terminated"

    if (( ${#terminated_ids[@]} > 0 )); then
        info "Waiting for instances to fully terminate..."
        if aws ec2 wait instance-terminated \
            --region "$REGION" \
            --instance-ids "${terminated_ids[@]}"
        then
            success "All instances fully terminated"
        else
            warn "Wait timed out — proceeding anyway, SG deletion may fail if ENIs remain"
        fi
    fi

    return 0
}


# ---------------------------------------------------------------------------
# NAT instance configuration
# ---------------------------------------------------------------------------

enable_nat_instance() {
    local bastion_id bastion_eni bastion_sg
    local private_subnet private_rtb private_cidr
    local source_dest_check current_route

    bastion_id=$(awk -F'|' -v name="$BASTION_NAME" '$2==name{print $1; exit}' "$EC2_DB")
    [ -z "$bastion_id" ] && { error "Bastion instance not found in ec2.db"; return 1; }

    bastion_eni=$(aws ec2 describe-instances \
        --region "$REGION" \
        --instance-ids "$bastion_id" \
        --query 'Reservations[0].Instances[0].NetworkInterfaces[0].NetworkInterfaceId' \
        --output text) || { error "Failed to get Bastion ENI"; return 1; }

    [ -z "$bastion_eni" ] || [ "$bastion_eni" = "None" ] && { error "Bastion ENI not found"; return 1; }

    private_subnet=$(awk -F'|' '$3=="private"{print $1; exit}' "$SUBNET_DB")
    [ -z "$private_subnet" ] && { error "Private subnet not found"; return 1; }

    private_rtb=$(awk -F'|' -v subnet="$private_subnet" '$4==subnet{print $2; exit}' "$ASSOC_DB")
    [ -z "$private_rtb" ] && { error "Private Route Table not found"; return 1; }

    private_cidr=$(aws ec2 describe-subnets \
        --region "$REGION" \
        --subnet-ids "$private_subnet" \
        --query 'Subnets[0].CidrBlock' \
        --output text) || { error "Failed to determine private subnet CIDR"; return 1; }

    bastion_sg=$(awk -F'|' -v name="$BASTION_SG_NAME" '$2==name{print $1; exit}' "$SG_DB")
    [ -z "$bastion_sg" ] && { error "Bastion Security Group not found"; return 1; }

    # 1. Source/destination check
    info "Checking source/destination check..."
    source_dest_check=$(aws ec2 describe-network-interfaces \
        --region "$REGION" \
        --network-interface-ids "$bastion_eni" \
        --query 'NetworkInterfaces[0].SourceDestCheck' \
        --output text)

    if [ "$source_dest_check" = "False" ]; then
        success "Source/destination check already disabled"
    else
        info "Disabling source/destination check..."
        aws ec2 modify-network-interface-attribute \
            --region "$REGION" \
            --network-interface-id "$bastion_eni" \
            --no-source-dest-check || { error "Failed to disable source/destination check"; return 1; }
        success "Source/destination check disabled"
    fi

    # 2. NAT route in private route table
    info "Checking NAT route..."
    current_route=$(aws ec2 describe-route-tables \
        --region "$REGION" \
        --route-table-ids "$private_rtb" \
        --query "RouteTables[0].Routes[?DestinationCidrBlock=='0.0.0.0/0'].NetworkInterfaceId" \
        --output text)

    if [ "$current_route" = "$bastion_eni" ]; then
        success "NAT route already configured"
    else
        aws ec2 replace-route \
            --region "$REGION" \
            --route-table-id "$private_rtb" \
            --destination-cidr-block 0.0.0.0/0 \
            --network-interface-id "$bastion_eni" >/dev/null 2>&1 ||
        aws ec2 create-route \
            --region "$REGION" \
            --route-table-id "$private_rtb" \
            --destination-cidr-block 0.0.0.0/0 \
            --network-interface-id "$bastion_eni" >/dev/null 2>&1 || {
                error "Failed to configure NAT route"
                return 1
            }
        sed -i "/^$private_rtb|/d" "$ROUTES_DB"
        echo "$private_rtb|private-nat-route|0.0.0.0/0|$bastion_eni|active" >> "$ROUTES_DB"
        success "NAT route configured"
    fi

    # 3. SG rule allowing private subnet traffic through Bastion
    info "Checking Bastion SG rule for private subnet..."
    if aws ec2 describe-security-groups \
        --region "$REGION" \
        --group-ids "$bastion_sg" \
        --query 'SecurityGroups[0].IpPermissions[].IpRanges[].CidrIp' \
        --output text | tr '\t' '\n' | grep -Fxq "$private_cidr"
    then
        success "Private subnet SG rule already present"
    else
        aws ec2 authorize-security-group-ingress \
            --region "$REGION" \
            --group-id "$bastion_sg" \
            --protocol -1 \
            --cidr "$private_cidr" >/dev/null 2>&1 || {
                error "Failed to update Bastion SG"
                return 1
            }
        echo "$bastion_sg|$BASTION_SG_NAME|-1|all|$private_cidr|(none)" >> "$SG_RULES_DB"
        success "Private subnet SG rule added"
    fi

    success "NAT instance configuration complete"

    warn "Run this bootstrap script on the Bastion to enable kernel forwarding:"
    cat << 'BOOTSTRAP'

#!/bin/bash
sudo sysctl -w net.ipv4.ip_forward=1
echo "net.ipv4.ip_forward = 1" | sudo tee -a /etc/sysctl.conf
sudo iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
sudo yum install -y iptables-services
sudo service iptables save

BOOTSTRAP
}


# ---------------------------------------------------------------------------
# SSH shortcuts
# ---------------------------------------------------------------------------

load_aws_key() {
    ssh-add -l | grep -q "$KEY_NAME" && { success "AWS key already loaded"; return 0; }
    ssh-add "$KEY_PATH"
}


refresh_bastion_access_in_sg() {
    local bastion_sg_id old_ip new_ip

    bastion_sg_id=$(awk -F'|' -v name="$BASTION_SG_NAME" '$2==name{print $1; exit}' "$SG_DB")
    [ -z "$bastion_sg_id" ] && { error "Bastion Security Group not found"; return 1; }

    new_ip=$(curl -fsS4 https://checkip.amazonaws.com)
    [ -z "$new_ip" ] && { error "Failed to determine public IP"; return 1; }

    old_ip=$(aws ec2 describe-security-groups \
        --region "$REGION" \
        --group-ids "$bastion_sg_id" \
        --query 'SecurityGroups[0].IpPermissions[?FromPort==`22`].IpRanges[0].CidrIp' \
        --output text)

    if [ "$old_ip" = "$new_ip/32" ]; then
        success "SSH access already current: $new_ip/32"
        return 0
    fi

    [ "$old_ip" != "None" ] && [ -n "$old_ip" ] &&
        aws ec2 revoke-security-group-ingress \
            --region "$REGION" \
            --group-id "$bastion_sg_id" \
            --protocol tcp --port 22 \
            --cidr "$old_ip" >/dev/null 2>&1

    aws ec2 authorize-security-group-ingress \
        --region "$REGION" \
        --group-id "$bastion_sg_id" \
        --protocol tcp --port 22 \
        --cidr "$new_ip/32" >/dev/null 2>&1 || {
            error "Failed to update SSH access rule"
            return 1
        }

    sed -i "/^$bastion_sg_id|.*|tcp|22|/d" "$SG_RULES_DB"
    echo "$bastion_sg_id|$BASTION_SG_NAME|tcp|22|$new_ip/32|(none)" >> "$SG_RULES_DB"

    success "SSH access updated: $old_ip → $new_ip/32"
}


update_bastion_ip_in_local_ssh() {
    local ip
    ip=$(aws ec2 describe-instances \
        --region "$REGION" \
        --filters \
            "Name=tag:Name,Values=$BASTION_NAME" \
            "Name=instance-state-name,Values=running" \
        --query 'Reservations[].Instances[].PublicIpAddress' \
        --output text)

    [ -z "$ip" ] || [ "$ip" = "None" ] && { error "Bastion public IP not found"; return 1; }

    sed -i "/^Host bastion$/,/^$/ s/^    HostName .*/    HostName $ip/" ~/.ssh/config
    success "SSH config updated: $ip"
}


ssh_bastion() {
    load_aws_key || return 1
    refresh_bastion_access_in_sg || return 1

    local bastion_ip
    bastion_ip=$(aws ec2 describe-instances \
        --region "$REGION" \
        --filters \
            "Name=tag:Name,Values=$BASTION_NAME" \
            "Name=instance-state-name,Values=running" \
        --query 'Reservations[].Instances[].PublicIpAddress' \
        --output text)

    [ -z "$bastion_ip" ] || [ "$bastion_ip" = "None" ] && {
        error "Running Bastion instance not found"
        return 1
    }

    ssh -A -i "$KEY_PATH" ec2-user@"$bastion_ip"
}


ssh_webserver() {
    load_aws_key || return 1
    refresh_bastion_access_in_sg

    local bastion_ip web_ip

    bastion_ip=$(aws ec2 describe-instances \
        --region "$REGION" \
        --filters \
            "Name=tag:Name,Values=$BASTION_NAME" \
            "Name=instance-state-name,Values=running" \
        --query 'Reservations[].Instances[].PublicIpAddress' \
        --output text)

    web_ip=$(aws ec2 describe-instances \
        --region "$REGION" \
        --filters \
            "Name=tag:Name,Values=$WEBSERVER_NAME" \
            "Name=instance-state-name,Values=running" \
        --query 'Reservations[].Instances[].PrivateIpAddress' \
        --output text)

    [ -z "$bastion_ip" ] || [ "$bastion_ip" = "None" ] && { error "Bastion public IP not found"; return 1; }
    [ -z "$web_ip" ]     || [ "$web_ip" = "None" ]     && { error "WebServer private IP not found"; return 1; }

    ssh -A -i "$KEY_PATH" ec2-user@"$bastion_ip" \
        -t "ssh ec2-user@$web_ip"
}
