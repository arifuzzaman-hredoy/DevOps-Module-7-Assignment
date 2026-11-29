# Part A — Basic 3-Tier Architecture: Deployment Evidence

Captured from the live AWS account while the stack was running.

| Item | Value |
|------|-------|
| AWS account | `210041263845` |
| Region | `ap-southeast-2` (Sydney) |
| VPC | `vpc-0225eaf572d2333a8` (`taskflow-vpc`, `10.30.0.0/16`) |
| Frontend public IP | `3.27.69.107` |
| Backend private IP | `10.30.2.10` |
| RDS endpoint | `taskflow-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com:3306` |
| Provisioned with | Terraform (`infrastructure/basic`) |
| Status | Verified end to end, then destroyed with `terraform destroy` |

## 1. Subnets

| Name | Subnet ID | CIDR | AZ | Auto-assign public IPv4 |
|------|-----------|------|----|--------------------------|
| taskflow-public-a | `subnet-0f4e538ee632302a2` | `10.30.1.0/24` | ap-southeast-2a | **true** |
| taskflow-private-app-a | `subnet-04a94bd3e7d0e92ba` | `10.30.2.0/24` | ap-southeast-2a | false |
| taskflow-private-db-a | `subnet-02a85f1e433b86c96` | `10.30.3.0/24` | ap-southeast-2a | false |
| taskflow-private-db-c | `subnet-005f6dd732321816e` | `10.30.4.0/24` | ap-southeast-2c | false |

The database subnet group spans two AZs because RDS requires at least two subnets in
different Availability Zones.

## 2. Route tables

| Route table | Destination | Target | Associated subnet |
|-------------|-------------|--------|-------------------|
| taskflow-public-rt (`rtb-04d4bc0b3ce98139f`) | `0.0.0.0/0` | `igw-0edddcd65647c9da6` | taskflow-public-a |
| taskflow-private-rt (`rtb-0c23b7995fcce3146`) | `0.0.0.0/0` | `nat-00b75d6918ce8668c` | taskflow-private-app-a |
| taskflow-db-rt (`rtb-01a212a6f9226052c`) | `10.30.0.0/16` only | `local` | taskflow-private-db-a, taskflow-private-db-c |

The DB route table has **no default route**, so the database tier cannot reach the
internet at all.

## 3. Security groups

| Security group | Inbound rule | Source |
|----------------|--------------|--------|
| taskflow-sg-frontend (`sg-05c29df82a49ceed0`) | TCP 80, 443 | `0.0.0.0/0` |
| taskflow-sg-backend (`sg-0c98c6fa37b30943f`) | TCP 8080 | `sg-05c29df82a49ceed0` (frontend SG only) |
| taskflow-sg-db (`sg-0f278471a1cc72f97`) | TCP 3306 | `sg-0c98c6fa37b30943f` (backend SG only) |

No security group references a CIDR for the private tiers: access is granted by
security-group membership, not by IP range.

## 4. RDS instance

```json
{
  "Id": "taskflow-mysql",
  "Engine": "mysql",
  "Status": "available",
  "Class": "db.t3.micro",
  "Public": false,
  "MultiAZ": false,
  "Endpoint": "taskflow-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com",
  "SubnetGroup": "taskflow-db-subnets",
  "SGs": ["sg-0f278471a1cc72f97"]
}
```

`PubliclyAccessible = false`, and the only attached security group accepts 3306 from
the backend security group.

## 5. End-to-end connectivity tests

### Test 1 — Browser / public entry point → frontend

```text
$ curl -s http://3.27.69.107/api/health
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
```

### Test 2 — Frontend → backend (run inside the VPC with SSM Run Command)

```text
=== TEST 1: frontend -> backend private API ===
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}

HTTP status: 200
```

### Test 3 — Backend → RDS MySQL

```text
=== TEST 2: backend -> RDS MySQL 3306 ===
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}

TCP 3306 to RDS: OK
```

### Test 4 — Data written and read back through the API

```text
POST /api/items {"title":"Provision the custom VPC and subnets"}
=> {"id":1,"status":"created","title":"Provision the custom VPC and subnets"}

POST /api/items {"title":"Harden security groups tier by tier"}
=> {"id":2,"status":"created","title":"Harden security groups tier by tier"}

GET /api/items
=> {
     "count": 2,
     "items": [
       {"id":2,"title":"Harden security groups tier by tier","created_at":"2026-11-29 04:06:56"},
       {"id":1,"title":"Provision the custom VPC and subnets","created_at":"2026-11-29 04:06:56"}
     ]
   }
```

## 6. Security boundary tests (from outside AWS)

| Target | Port | Result | Why |
|--------|------|--------|-----|
| `3.27.69.107` (frontend public IP) | 80 | **open** | Public entry point, allowed by `sg-frontend` |
| `3.27.69.107` | 8080 | closed | Only 80/443 are allowed inbound |
| `taskflow-mysql...rds.amazonaws.com` | 3306 | closed | RDS is not publicly accessible |
| `10.30.2.10` (backend private IP) | 8080 | closed | Private subnet has no internet route and no public IP |

These results confirm the intended boundary: only the presentation tier is reachable
from the internet, and only on HTTP/HTTPS.
