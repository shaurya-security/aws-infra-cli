#!/bin/bash

# infra.sh
#
# Orchestration layer. Sources the full script chain.
#
# Functions:
#   create_environment      — provision the full AWS stack
#   list_environment        — display all tracked resources
#   auto_delete_environment — destroy everything in dependency order

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/instance.sh"


list_environment() {
    list_vpcs
    list_dns
    list_subnets
    list_igws
    list_igw_attachments
    list_route_tables
    list_routes
    list_associations
    list_security_groups
    list_rules
    list_instances
}


create_environment() {
    local start_time end_time elapsed
    start_time=$(date +%s)

    header "Creating AWS Environment"

    # Network fabric — public side
    create_vpc           || return 1
    create_subnet        || return 1   # public subnet (first from pool)
    create_igw           || return 1
    attach_igw           || return 1
    create_route_table   || return 1   # public route table (first from pool)
    associate_route_table || return 1  # pairs public RT with public subnet
    create_route         || return 1   # 0.0.0.0/0 → IGW
    enable_dns           || return 1

    # Security groups (chained: Bastion → WebServer → Database)
    create_bastion_sg    || return 1
    create_webserver_sg  || return 1
    create_database_sg   || return 1

    # Network fabric — private side
    create_subnet        || return 1   # private subnet (second from pool)
    create_route_table   || return 1   # private route table (second from pool)
    associate_route_table || return 1  # pairs private RT with private subnet

    # Compute
    launch_bastion       || return 1
    launch_webserver     || return 1

    info "Waiting for instances to initialize..."
    sleep 10

    end_time=$(date +%s)
    elapsed=$(( end_time - start_time ))

    header "Environment Ready"
    success "Created in ${elapsed}s"
    echo
    echo "  Next steps:"
    echo "    ssh_bastion        — SSH into the Bastion"
    echo "    ssh_webserver      — SSH into the WebServer via Bastion"
    echo "    enable_nat_instance — configure NAT for private subnet"
    echo "    list_environment   — show all resources"
    echo "    auto_delete_environment — tear everything down"
}


auto_delete_environment() {
    local start_time end_time elapsed
    start_time=$(date +%s)

    header "Destroying AWS Environment"

    # Dependency order: innermost resources first
    delete_all_instances    || { error "EC2 termination failed"; return 1; }
    delete_all_rules        || { error "SG rule cleanup failed"; return 1; }
    delete_all_sgs          || { error "Security Group cleanup failed"; return 1; }
    delete_all_routes       || { error "Route cleanup failed"; return 1; }
    delete_all_associations || { error "Route table disassociation failed"; return 1; }
    delete_all_route_tables || { error "Route table deletion failed"; return 1; }
    detach_all_igws         || { error "IGW detachment failed"; return 1; }
    delete_all_igws         || { error "IGW deletion failed"; return 1; }
    delete_all_subnets      || { error "Subnet deletion failed"; return 1; }
    delete_all_vpcs         || { error "VPC deletion failed"; return 1; }

    # Clear DNS tracking (no AWS resource to delete)
    > "$DNS_DB"

    end_time=$(date +%s)
    elapsed=$(( end_time - start_time ))

    header "Environment Destroyed"
    success "Cleaned up in ${elapsed}s"
}
