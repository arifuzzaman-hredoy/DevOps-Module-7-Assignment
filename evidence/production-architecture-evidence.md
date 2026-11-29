# Part B — Production-Ready 3-Tier Architecture: Deployment Evidence

Captured from the live AWS account while the stack was running.

| Item | Value |
|------|-------|
| AWS account | `210041263845` |
| Region | `ap-southeast-2` (Sydney) |
| VPC | `vpc-007c72b61bdaf0f87` (`taskflow-prod-vpc`, `10.40.0.0/16`) |
| Availability Zones | `ap-southeast-2a` and `ap-southeast-2c` |
| Application URL | `http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com` |
| Provisioned with | Terraform (`infrastructure/production`) |
| Status | Verified end to end, then destroyed with `terraform destroy` |

---

## 1. Network layout

Eight subnets, spread evenly over two Availability Zones.

| Tier | Subnet name | Subnet ID | CIDR | AZ | Public IP on launch |
|------|-------------|-----------|------|----|---------------------|
| Edge (ALB + NAT) | taskflow-prod-public-a | `subnet-09bcb072ae638bd7a` | `10.40.1.0/24` | 2a | yes |
| Edge (ALB + NAT) | taskflow-prod-public-c | `subnet-0829fabaf9524a15f` | `10.40.2.0/24` | 2c | yes |
| Frontend | taskflow-prod-private-frontend-a | `subnet-0ded40a45b622e501` | `10.40.11.0/24` | 2a | no |
| Frontend | taskflow-prod-private-frontend-c | `subnet-0d5b6c408e23cbb86` | `10.40.12.0/24` | 2c | no |
| Backend | taskflow-prod-private-backend-a | `subnet-0f7eaad75fdd034a2` | `10.40.21.0/24` | 2a | no |
| Backend | taskflow-prod-private-backend-c | `subnet-042f9e2b368109229` | `10.40.22.0/24` | 2c | no |
| Database | taskflow-prod-private-db-a | `subnet-09d2781195f5ac1f8` | `10.40.31.0/24` | 2a | no |
| Database | taskflow-prod-private-db-c | `subnet-0064119651d3e7105` | `10.40.32.0/24` | 2c | no |

Only the two edge subnets auto-assign public IPv4 addresses, and even there the only
things running are the load balancer nodes and the NAT gateways. Every EC2 instance and
the database live in a subnet that has no route to the internet gateway.

## 2. Route tables

| Route table | ID | Default route | Attached subnets |
|-------------|----|---------------|------------------|
| taskflow-prod-public-rt | `rtb-0c19ccf3d012e6dac` | `0.0.0.0/0` → `igw-06026f9ad584a1824` | public-a, public-c |
| taskflow-prod-private-rt-a | `rtb-0b84a144cef80c473` | `0.0.0.0/0` → `nat-028f20219f90f9b11` | frontend-a, backend-a |
| taskflow-prod-private-rt-c | `rtb-08f179b2246645e64` | `0.0.0.0/0` → `nat-065a86e89e7003527` | frontend-c, backend-c |
| taskflow-prod-db-rt | `rtb-054907d040ffbf3fa` | **none** (local only) | db-a, db-c |

The database route table has exactly one route — `10.40.0.0/16 → local`. There is no
`0.0.0.0/0` entry at all, so the database tier physically cannot reach the internet and
nothing on the internet can initiate a connection to it.

## 3. NAT gateways — one per Availability Zone

| NAT gateway | ID | Subnet | Elastic IP | State |
|-------------|----|--------|------------|-------|
| taskflow-prod-nat-a | `nat-028f20219f90f9b11` | public-a (2a) | `32.237.67.178` | available |
| taskflow-prod-nat-c | `nat-065a86e89e7003527` | public-c (2c) | `52.64.8.104` | available |

Each private route table points at the NAT gateway in its own AZ. If one AZ fails, the
surviving AZ still has a working egress path; a single shared NAT gateway would have made
the whole private tier dependent on one Availability Zone.

## 4. Security groups — chained, never CIDR-based

| Security group | ID | Inbound rule | Source | Description shown in console |
|----------------|----|--------------|--------|------------------------------|
| taskflow-prod-sg-alb | `sg-0f79a485bdbedbc1c` | TCP 80 | `0.0.0.0/0` | HTTP from internet |
| taskflow-prod-sg-alb | `sg-0f79a485bdbedbc1c` | TCP 443 | `0.0.0.0/0` | HTTPS from internet |
| taskflow-prod-sg-frontend | `sg-0ecdd1d0451e668db` | TCP 80 | `sg-0f79a485bdbedbc1c` (ALB SG) | HTTP from the load balancer only |
| taskflow-prod-sg-backend | `sg-052d1da02c12147e3` | TCP 8080 | `sg-0f79a485bdbedbc1c` (ALB SG) | API traffic from the load balancer only |
| taskflow-prod-sg-db | `sg-003c67297ab08a08b` | TCP 3306 | `sg-052d1da02c12147e3` (backend SG) | MySQL from the backend tier only |

The chain is: internet → ALB → frontend/backend → database. Each tier accepts traffic
only from the security group of the tier above it, so no instance can be reached just
because it happens to sit in the right subnet.

## 5. Application Load Balancer

```json
{
  "Name": "taskflow-prod-alb",
  "Type": "application",
  "Scheme": "internet-facing",
  "State": "active",
  "DNSName": "taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com",
  "AvailabilityZones": ["ap-southeast-2c", "ap-southeast-2a"],
  "SecurityGroups": ["sg-0f79a485bdbedbc1c"]
}
```

### Listeners and rules

| Priority | Condition | Action |
|----------|-----------|--------|
| 10 | Path is `/api/*` | Forward to `taskflow-prod-tg-backend` |
| default | If no other rule applies | Forward to `taskflow-prod-tg-frontend` |

The ALB is the only component with a public DNS name. It terminates client connections and
re-originates them to private targets, so the frontend and backend never see traffic that
did not pass through the load balancer.

## 6. Target groups and registered targets

| Target group | Port | Targets | Healthy | Unhealthy |
|--------------|------|---------|---------|-----------|
| taskflow-prod-tg-frontend | 80 | 2 | **2** | 0 |
| taskflow-prod-tg-backend | 8080 | 2 | **2** | 0 |

| Target group | Instance | Name | Port |
|--------------|----------|------|------|
| frontend | `i-0325f218cf98f5c3c` | taskflow-prod-frontend-1 | 80 |
| frontend | `i-03ba3651aa6ccfe9f` | taskflow-prod-frontend-2 | 80 |
| backend | `i-0377f15f017b2153e` | taskflow-prod-backend-1 | 8080 |
| backend | `i-0f1862932010c306f` | taskflow-prod-backend-2 | 8080 |

Health check configuration:

- Frontend: `GET /` on the traffic port, expects HTTP 200.
- Backend: `GET /api/health` on the traffic port, expects HTTP 200. That endpoint queries
  MySQL, so a target is only marked healthy when the whole path to the database works.

## 7. Amazon RDS — Multi-AZ

```json
{
  "DBInstanceIdentifier": "taskflow-prod-mysql",
  "Engine": "mysql",
  "EngineVersion": "8.0.46",
  "DBInstanceClass": "db.t3.micro",
  "DBInstanceStatus": "available",
  "MultiAZ": true,
  "AvailabilityZone": "ap-southeast-2c",
  "SecondaryAvailabilityZone": "ap-southeast-2a",
  "PubliclyAccessible": false,
  "Endpoint": "taskflow-prod-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com",
  "Port": 3306,
  "DBSubnetGroup": "taskflow-prod-db-subnets",
  "VpcSecurityGroups": ["sg-003c67297ab08a08b"]
}
```

In the console the Configuration tab shows **Multi-AZ: Yes** with **Secondary Zone:
ap-southeast-2a**, and the Connectivity & security tab shows **Internet access gateway:
Disabled**. RDS keeps a synchronous standby in the second AZ, so an AZ failure triggers an
automatic failover without losing committed transactions.

## 8. End-to-end tests through the load balancer

### 8.1 Health check through the ALB (path-based routing to the backend tier)

```text
$ curl -s http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com/api/health
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
```

This proves the `/api/*` rule routed the request to the backend target group, the backend
reached RDS, and the database answered.

### 8.2 Frontend served by the default rule

```text
GET /  ->  200, 11522 bytes, contains "TaskFlow"
```

### 8.3 Write and read back through the ALB

```text
POST /api/items {"title":"Deploy the internet-facing ALB"}
=> {"id":1,"status":"created","title":"Deploy the internet-facing ALB"}

POST /api/items {"title":"Keep every app tier private"}
=> {"id":2,"status":"created","title":"Keep every app tier private"}

GET /api/items
=> {
     "count": 2,
     "items": [
       {"id":2,"title":"Keep every app tier private","created_at":"2026-11-29 10:23:59"},
       {"id":1,"title":"Deploy the internet-facing ALB","created_at":"2026-11-29 10:23:59"}
     ]
   }
```

## 9. Summary of what makes this "production-ready" compared with Part A

| Concern | Part A (basic) | Part B (production) |
|---------|----------------|---------------------|
| Availability Zones | 1 (plus a second subnet for RDS only) | 2, for every tier |
| Entry point | Nginx on a public EC2 instance | Internet-facing Application Load Balancer |
| Application instances | 1 frontend, 1 backend | 2 frontend, 2 backend, all private |
| Frontend exposure | Public IP, open to the internet | Private subnet, reachable only via the ALB |
| NAT | 1 NAT gateway | 1 NAT gateway per AZ |
| Database | Single-AZ | Multi-AZ with automatic failover |
| Routing | One listener, Nginx proxies `/api/` | ALB path-based routing with two target groups |
| Health checking | None | ALB health checks on both tiers, backend check touches the DB |
| Database credentials | SSM SecureString, read at boot | SSM SecureString, read at boot |
| Internet path to the DB | None | None |
