# AWS Infrastructure Audit - Genuine CLI Evidence

Captured: 2026-11-27 10:40:17 UTC
Account: ACCOUNT_ID (redacted) | Region: ap-southeast-2 | AWS CLI v2
Source: live aws CLI read-only describe calls. No resources were created, modified, or deleted.

## VPCs
`ec2 describe-vpcs --query Vpcs[].{VpcId:VpcId,Cidr:CidrBlock,IsDefault:IsDefault,Name:Tags[?Key=='Name']|[0].Value} --output json`
```json
[
    {
        "VpcId": "vpc-0e7790a9ce56b842b",
        "Cidr": "172.31.0.0/16",
        "IsDefault": true,
        "Name": null
    },
    {
        "VpcId": "vpc-0c5e71023b9329a3f",
        "Cidr": "10.0.0.0/24",
        "IsDefault": false,
        "Name": "Hredoy-VPC"
    }
]
```

## Subnets
`ec2 describe-subnets --query Subnets[].{SubnetId:SubnetId,VpcId:VpcId,Cidr:CidrBlock,AZ:AvailabilityZone,Public:MapPublicIpOnLaunch} --output json`
```json
[
    {
        "SubnetId": "subnet-0934528779219f7ce",
        "VpcId": "vpc-0e7790a9ce56b842b",
        "Cidr": "172.31.32.0/20",
        "AZ": "ap-southeast-2b",
        "Public": true
    }
]
```

## Internet Gateways
`ec2 describe-internet-gateways --query InternetGateways[].{Id:InternetGatewayId,Vpc:Attachments[0].VpcId} --output json`
```json
[
    {
        "Id": "igw-0fe5ae61718df4d46",
        "Vpc": "vpc-0e7790a9ce56b842b"
    }
]
```

## NAT Gateways
`ec2 describe-nat-gateways --query NatGateways[].{Id:NatGatewayId,Vpc:VpcId,State:State} --output json`
```json
[]
```

## Route Tables
`ec2 describe-route-tables --query RouteTables[].{Id:RouteTableId,Vpc:VpcId,Routes:Routes[].{Cidr:DestinationCidrBlock,Gw:GatewayId,Nat:NatGatewayId}} --output json`
```json
[
    {
        "Id": "rtb-0cb30748bbe9afca6",
        "Vpc": "vpc-0c5e71023b9329a3f",
        "Routes": [
            {
                "Cidr": "10.0.0.0/24",
                "Gw": "local",
                "Nat": null
            }
        ]
    },
    {
        "Id": "rtb-0373db92f874bd9ff",
        "Vpc": "vpc-0e7790a9ce56b842b",
        "Routes": [
            {
                "Cidr": "172.31.0.0/16",
                "Gw": "local",
                "Nat": null
            },
            {
                "Cidr": "0.0.0.0/0",
                "Gw": "igw-0fe5ae61718df4d46",
                "Nat": null
            }
        ]
    }
]
```

## EC2 Instances
`ec2 describe-instances --query Reservations[].Instances[].{InstanceId:InstanceId,State:State.Name,Type:InstanceType,AZ:Placement.AvailabilityZone,PrivateIp:PrivateIpAddress,Name:Tags[?Key=='Name']|[0].Value} --output json`
```json
[
    {
        "InstanceId": "i-022147a57338e9383",
        "State": "running",
        "Type": "t3.small",
        "AZ": "ap-southeast-2b",
        "PrivateIp": "172.31.44.86",
        "Name": "taskflow-production-server"
    }
]
```

## RDS Instances
`rds describe-db-instances --query DBInstances[].{Id:DBInstanceIdentifier,Engine:Engine,Status:DBInstanceStatus,Public:PubliclyAccessible} --output json`
```json
[]
```

## Load Balancers
`elbv2 describe-load-balancers --query LoadBalancers[].{Name:LoadBalancerName,Type:Type,Scheme:Scheme} --output json`
```json
[]
```

## Target Groups
`elbv2 describe-target-groups --query TargetGroups[].{Name:TargetGroupName,Port:Port,Protocol:Protocol} --output json`
```json
[]
```

## Security Groups
`ec2 describe-security-groups --query SecurityGroups[].{Id:GroupId,Name:GroupName,Vpc:VpcId} --output json`
```json
[
    {
        "Id": "sg-0e9b354e18267359d",
        "Name": "default",
        "Vpc": "vpc-0e7790a9ce56b842b"
    },
    {
        "Id": "sg-0d9944da0871de2df",
        "Name": "default",
        "Vpc": "vpc-0c5e71023b9329a3f"
    },
    {
        "Id": "sg-05e884a2e790cac78",
        "Name": "launch-wizard-2",
        "Vpc": "vpc-0e7790a9ce56b842b"
    }
]
```

