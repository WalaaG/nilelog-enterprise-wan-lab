#!/bin/bash
 
  

# Create VPC 10.10.0.0/16
check_vpc=$(aws ec2 describe-vpcs --region eu-north-1 --filters "Name=tag:Name,Values=nilelog-aws-vpc" | grep -oP '(?<="VpcId": ")[^"]*')

if [ "$check_vpc" == "" ]; then
  vpc_result=$(aws ec2 create-vpc \
    --cidr-block 10.10.0.0/16 \
    --region eu-north-1 \
    --instance-tenancy default \
    --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=nilelog-aws-vpc}]" \
    --output json)

  vpc_id=$(echo "$vpc_result" | grep -oP '(?<="VpcId": ")[^"]*')

  if [ "$vpc_id" == "" ]; then
    echo "VPC creation failed"
    exit 1
  fi
  echo "VPC created successfully with ID: $vpc_id"
else
  echo "VPC already exists with ID: $check_vpc"
  vpc_id=$check_vpc
  echo "VPC ID: $vpc_id"
fi

#----------------------------------------------------------
# Create public subnet 10.10.1.0/24 in eu-north-1a
creat_subnet()
{
  # $1 subnet number $2 az $3 public/private 
check_subnet=$(aws ec2 describe-subnets --region eu-north-1 --filters "Name=vpc-id,Values=$vpc_id" "Name=tag:Name,Values=nilelog-aws-$3-$1" | grep -oP '(?<="SubnetId": ")[^"]*')

if [ "$check_subnet" == "" ]; then
  echo "Subnet $1 will be created"

  PUBLIC_SUBNET=$(aws ec2 create-subnet \
    --vpc-id "$vpc_id" \
    --cidr-block 10.10.$1.0/24  --region eu-north-1 \
    --availability-zone eu-north-1$2 \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=nilelog-aws-$3-$1}]" \
    --output json)

  subnet_id=$(echo "$PUBLIC_SUBNET" | grep -oP '(?<="SubnetId": ")[^"]*')
  echo "$subnet_id"

  if [ "$subnet_id" == "" ]; then
    echo "Public Subnet creation failed"
    exit 1
  fi
  echo "Public Subnet $1 created successfully"
else
  echo "subnet $1 already exists"
  subnet_id=$check_subnet
  echo "subnet $1 ID: $subnet_id"
fi
}

creat_subnet 1 a public
sub1_id=$subnet_id
creat_subnet 2 b public
sub2_id=$subnet_id

creat_subnet 3 a private
sub3_id=$subnet_id

creat_subnet 4 b private  
sub4_id=$subnet_id



 #creat igw + attach
check_igw=$(aws ec2 describe-internet-gateways --region eu-north-1 --filters "Name=tag:Name,Values=nilelog-aws-igw" | grep -oP '(?<="InternetGatewayId": ")[^"]*')
  if [ "$check_igw" == "" ]; then
  echo "IGW will be created"


  IGW=$(aws ec2 create-internet-gateway \
  --tag-specifications ResourceType=internet-gateway,Tags="[{Key=Name,Value=nilelog-aws-igw}]" --region eu-north-1 \
  --output json)

  igw_id=$(echo "$IGW" | grep -oP '(?<="InternetGatewayId": ")[^"]*')
    echo "$igw_id"

   if [ "$igw_id" == "" ]; then
    echo "IGW creation failed"
    exit 1
  fi
  echo "IGW created successfully"
else
  echo "IGW already exists"
  igw_id=$check_igw
  echo "IGW ID: $igw_id"
fi


igw_attach=$(aws ec2 describe-internet-gateways --region eu-north-1 --internet-gateway-ids $igw_id  | grep -oP '(?<="VpcId": ")[^"]*')
if [ "$igw_attach" != "$vpc_id" ]; then
    echo "Attaching IGW to VPC"

 attach_result=$(aws ec2 attach-internet-gateway \
  --region eu-north-1 \
  --vpc-id $vpc_id \
  --internet-gateway-id $igw_id)
 if [ "$attach_result" == "" ]; then
    echo "IGW attached to the vpc successfully"
  else
    echo "IGW  alreadyAssociated with the vpc" 
  fi
 else
  echo "IGW already attached with the vpc"
 fi
 
# ----------------------------------------------------------------------------
# create public route table
check_rtb=$(aws ec2 describe-route-tables --region eu-north-1 --filters "Name=vpc-id,Values=$vpc_id" "Name=tag:Name,Values=nilelog-aws-public-rt" | grep -oP '(?<="RouteTableId": ")[^"]*' | uniq)

if [ "$check_rtb" == "" ]; then
    echo "public route table will be created"
    public_rtb_id=$(aws ec2 create-route-table --region eu-north-1 --vpc-id "$vpc_id" --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=nilelog-aws-public-rt}]" --output json | grep -oP '(?<="RouteTableId": ")[^"]*' | uniq)
    if [ "$public_rtb_id" == "" ]; then
        echo "Error in create public route table"
        exit 1
    fi
    echo "public route table created."

    # create public route
    route_result=$(aws ec2 create-route --region eu-north-1 --route-table-id "$public_rtb_id" \
        --destination-cidr-block 0.0.0.0/0 --gateway-id "$igw_id" | grep -o 'true')
    echo "$route_result"
    if [ "$route_result" != "true" ]; then
        echo "public route creation failed"
        exit 1
    fi
    echo "public route created"
else
    echo "public route table already exist"
    public_rtb_id="$check_rtb"
fi

echo "$public_rtb_id"

# associate public route table to the public subnets
aws ec2 associate-route-table --region eu-north-1 --route-table-id "$public_rtb_id" --subnet-id "$sub1_id"
aws ec2 associate-route-table --region eu-north-1 --route-table-id "$public_rtb_id" --subnet-id "$sub2_id"

# ----------------------------------------------------------------------------
# create private route table
check_rtb=$(aws ec2 describe-route-tables --region eu-north-1 --filters "Name=vpc-id,Values=$vpc_id" "Name=tag:Name,Values=nilelog-aws-private-rt" | grep -oP '(?<="RouteTableId": ")[^"]*' | uniq)

if [ "$check_rtb" == "" ]; then
    echo "private route table will be created"
    private_rtb_id=$(aws ec2 create-route-table --region eu-north-1 --vpc-id "$vpc_id" --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=nilelog-aws-private-rt}]" --output json | grep -oP '(?<="RouteTableId": ")[^"]*' | uniq)
    if [ "$private_rtb_id" == "" ]; then
        echo "Error in create private route table"
        exit 1
    fi
    echo "private route table created."
else
    echo "private route table already exist"
    private_rtb_id="$check_rtb"
fi

echo "$private_rtb_id"

# associate private route table to the private subnets
aws ec2 associate-route-table --region eu-north-1 --route-table-id "$private_rtb_id" --subnet-id "$sub3_id"
aws ec2 associate-route-table --region eu-north-1 --route-table-id "$private_rtb_id" --subnet-id "$sub4_id"



##===========================================ACL=================================================


# print my ip address
my_ip=$(curl -s https://checkip.amazonaws.com)/32
echo "My IP address is $my_ip"
echo "vpcid is $vpc_id"
echo "subid is $sub1_id"

# create acl (check first so vpc.sh doesn't create duplicates)
check_acl=$(aws ec2 describe-network-acls --region eu-north-1 --filters "Name=vpc-id,Values=$vpc_id" "Name=tag:Name,Values=nilelog-aws-acl" | grep -oP '(?<="NetworkAclId": ")[^"]*' | uniq)

if [ "$check_acl" == "" ]; then
  ACL=$(aws ec2 create-network-acl --vpc-id "$vpc_id" --region eu-north-1 \
    --tag-specifications "ResourceType=network-acl,Tags=[{Key=Name,Value=nilelog-aws-acl}]" \
    --query 'NetworkAcl.NetworkAclId' \
    --output text)
  echo "ACL created: $ACL"

  # inbound rule (All Traffic from My IP  )
  aws ec2 create-network-acl-entry --network-acl-id "$ACL" --region eu-north-1 \
    --ingress --rule-number 100 --protocol -1 \
    --cidr-block "$my_ip" --rule-action allow

  # outbound rule (All Traffic to My IP)
  aws ec2 create-network-acl-entry --network-acl-id "$ACL" --region eu-north-1 \
    --egress --rule-number 100 --protocol -1 \
    --cidr-block "$my_ip" --rule-action allow
else
  echo "ACL already exists"
  ACL="$check_acl"
  echo "ACL is $ACL"
fi

# 1. هات رقم الربط القديم بتاع sub1_id
assoc_id=$(aws ec2 describe-network-acls \
  --region eu-north-1 \
  --filters "Name=association.subnet-id,Values=$sub1_id" \
  --query "NetworkAcls[0].Associations[?SubnetId=='$sub1_id'] | [0].NetworkAclAssociationId" \
  --output text)

echo "Old Association ID: $assoc_id"

# 2. استبدله بالـ NACL الجديد
aws ec2 replace-network-acl-association \
  --region eu-north-1 \
  --association-id "$assoc_id" \
  --network-acl-id "$ACL"

#============================================
# Optional: Hybrid Site-to-Site VPN (NileLog On-Prem CAI <-> AWS VGW)
# NOTE: Left commented out because AWS Site-to-Site VPN incurs hourly charges!
#
# vgw_id=$(aws ec2 create-vpn-gateway --region eu-north-1 \
#   --type ipsec.1 --amazon-side-asn 64512 \
#   --tag-specifications "ResourceType=vpn-gateway,Tags=[{Key=Name,Value=nilelog-aws-vgw}]" \
#   --query 'VpnGateway.VpnGatewayId' --output text)
#
# aws ec2 attach-vpn-gateway --region eu-north-1 \
#   --vpn-gateway-id "$vgw_id" --vpc-id "$vpc_id"
#
# cgw_id=$(aws ec2 create-customer-gateway --region eu-north-1 \
#   --type ipsec.1 --public-ip 198.51.100.2 --bgp-asn 65000 \
#   --tag-specifications "ResourceType=customer-gateway,Tags=[{Key=Name,Value=nilelog-cai-cgw}]" \
#   --query 'CustomerGateway.CustomerGatewayId' --output text)
#
# aws ec2 create-vpn-connection --region eu-north-1 \
#   --type ipsec.1 --customer-gateway-id "$cgw_id" --vpn-gateway-id "$vgw_id" \
#   --tag-specifications "ResourceType=vpn-connection,Tags=[{Key=Name,Value=nilelog-s2s-vpn}]"
#
# aws ec2 create-route --region eu-north-1 \
#   --route-table-id "$private_rtb_id" \
#   --destination-cidr-block 10.1.10.0/24 \
#   --gateway-id "$vgw_id"



