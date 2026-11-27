# AWS 3-Tier Architecture: From Basic to Production-Ready

> **Module:** AWS VPC & 3-Tier Application Deployment (Ostad Module 7 Assignment)
> **Author:** Arifuzzaman Hredoy
> **Region:** `ap-southeast-2` (Sydney, Australia)
> **Repository:** `DevOps-Module-7-Assignment`

---

## 1. Project Overview

This repository documents the design and implementation of a **3-tier web architecture on AWS**, progressing from a **basic single-AZ setup (Part A)** to a **production-ready, highly available, fully private setup (Part B)**, followed by a **comparison and reflection (Part C)**.

A 3-tier architecture separates an application into three logical layers:

| Tier | Responsibility | Typical AWS Service |
|------|----------------|---------------------|
| **Presentation (Frontend)** | Serves the web UI / static content | EC2 + Nginx (behind an ALB in production) |
| **Application (Backend)** | Business logic / REST API | Private EC2 |
| **Data (Database)** | Persistent storage | Amazon RDS (private) |

### Evidence Status (read this first)

To keep this submission **honest and reproducible**, every component is explicitly labelled:

- **Previously implemented** — resources that already exist in the live AWS account.
- **Newly verified** — the read-only audit captured in [`evidence/aws-infrastructure-audit.md`](evidence/aws-infrastructure-audit.md).
- **Design target (conceptual)** — the target 3-tier topology described in Parts A & B and shown in the diagrams. These components were **not** provisioned, to avoid unexpected AWS charges during the submission window.

> **No paid resources (NAT Gateway, ALB, RDS, additional EC2) were created for this submission, and no existing resource was modified or deleted.** Where live deployment evidence is therefore missing, the exact implementation procedure is documented so it can be reproduced.

---

## 2. Objectives

1. Design a **custom VPC** with a properly segmented CIDR plan across Availability Zones.
2. Implement a **basic 3-tier architecture** (public frontend, private app, private DB).
3. Evolve it into a **production-ready architecture** with an internet-facing **Application Load Balancer**, **multi-AZ** subnets, **target groups**, **health checks**, and **no direct public access** to app or DB tiers.
4. Verify **end-to-end connectivity** (Browser → ALB → Frontend → Backend → RDS).
5. Apply **security best practices** (least-privilege Security Groups, private data tier, no public IPs on app/DB).
6. Produce **original architecture diagrams**, **genuine AWS evidence**, and a **professional public repository**.

---

## 3. Architecture Overview

### CIDR Plan (target design)

| Segment | CIDR | AZ | Public? |
|---------|------|----|---------|
| VPC | `10.30.0.0/16` | — | — |
| Public Subnet A | `10.30.1.0/24` | ap-southeast-2a | Yes |
| Private Frontend A | `10.30.2.0/24` | ap-southeast-2a | No |
| Private Backend A | `10.30.3.0/24` | ap-southeast-2a | No |
| Public Subnet B | `10.30.4.0/24` | ap-southeast-2c | Yes |
| Private Frontend B | `10.30.5.0/24` | ap-southeast-2c | No |
| Private Backend B | `10.30.6.0/24` | ap-southeast-2c | No |
| Private DB A | `10.30.7.0/24` | ap-southeast-2a | No |
| Private DB B | `10.30.8.0/24` | ap-southeast-2c | No |

### Current live account state (verified)

The live account is **not** a 3-tier environment yet. The audit found:

- **Default VPC** `172.31.0.0/16` with a **single public subnet** `172.31.32.0/20` (AZ `ap-southeast-2b`).
- **One EC2 instance** `taskflow-production-server` (t3.small, running) in that subnet.
- An empty `Hredoy-VPC` (`10.0.0.0/24`) with **no subnets**.
- **No** NAT Gateway, **no** RDS, **no** ALB/Target Groups, **no** private subnets.

Full raw CLI output: [`evidence/aws-infrastructure-audit.md`](evidence/aws-infrastructure-audit.md).

---

## 4. Part A — Basic 3-Tier Architecture

**Status: Design target (conceptual) — not provisioned.**

### Topology

```
Internet
   |
Internet Gateway
   |
Public Subnet (10.30.1.0/24, AZ 2a)
   |  Frontend EC2 (Nginx)  +  NAT Gateway
   v
Private App Subnet (10.30.2.0/24, AZ 2a)
   |  Backend EC2 (API)
   v
Private DB Subnet (10.30.3.0/24, AZ 2a)
   |  Amazon RDS (private)
```

### Components & configuration

| Component | Configuration |
|-----------|---------------|
| VPC | `10.30.0.0/16`, DNS hostnames enabled |
| Internet Gateway | Attached to VPC; route `0.0.0.0/0` in public route table |
| NAT Gateway | In public subnet; route `0.0.0.0/0` in private route table for egress |
| Frontend EC2 | Public subnet, auto-assign public IP, SG allows `80/443` from ALB/Internet |
| Backend EC2 | Private app subnet, **no** public IP, SG allows app port only from Frontend SG |
| RDS | Private DB subnet, **not** publicly accessible, SG allows DB port only from Backend SG |
| Route Tables | Public RT → IGW; Private RT → NAT; DB RT → local only |

### Security Groups (least privilege)

- `sg-frontend`: inbound `80,443` from `0.0.0.0/0` (or ALB SG in production).
- `sg-backend`: inbound app port (e.g. `8080`) **only** from `sg-frontend`.
- `sg-db`: inbound DB port (e.g. `3306`/`5432`) **only** from `sg-backend`.

### Verification procedure (to run once provisioned)

```bash
# From frontend, confirm backend reachability
curl http://<backend-private-ip>:8080/health
# From backend, confirm DB reachability
nc -zv <rds-endpoint> 3306
```

---

## 5. Part B — Production-Ready 3-Tier Architecture

**Status: Design target (conceptual) — not provisioned.**

### Key production upgrades over Part A

1. **Multi-AZ** across `ap-southeast-2a` and `ap-southeast-2c` (high availability).
2. **Internet-facing Application Load Balancer** in public subnets — the only public entry point.
3. **Private frontend and backend tiers** — no direct public access; egress via NAT.
4. **Target Groups + Health Checks** for both frontend and backend.
5. **RDS Multi-AZ** in private DB subnets, not publicly accessible.
6. **No public IPs** on any EC2 in app/data tiers.

### Traffic flow

```
User Browser
   -> Internet Gateway
   -> Application Load Balancer (internet-facing, cross-AZ)
   -> Target Group A (Frontend EC2, private, 2 AZs)
   -> Target Group B (Backend EC2, private, 2 AZs)
   -> Amazon RDS (Multi-AZ, private)
```

### ALB configuration

| Setting | Value |
|---------|-------|
| Scheme | `internet-facing` |
| Subnets | Public subnets in AZ 2a + 2c |
| Listener | HTTP `:80` (forward to Target Group A) |
| Target Group A | Frontend EC2 instances, health check `GET /` |
| Target Group B | Backend EC2 instances, health check `GET /health` |
| Cross-zone load balancing | Enabled |

### Why this is "production-ready"

- **No single point of failure** — ALB + instances span two AZs.
- **No public attack surface** on app/DB — only the ALB is public.
- **Elastic** — target groups allow adding/removing instances without downtime.
- **Observable** — health checks drive routing and auto-recovery.

---

## 6. Part C — Comparison & Reflection

| Dimension | Part A (Basic) | Part B (Production) |
|-----------|----------------|---------------------|
| Availability | Single AZ | Multi-AZ (2a + 2c) |
| Public entry point | Frontend EC2 directly | Internet-facing ALB only |
| Frontend exposure | Public IP | Fully private |
| Backend exposure | Private | Private |
| Database | Private RDS | Private Multi-AZ RDS |
| Load balancing | None | ALB + Target Groups + Health Checks |
| Scalability | Manual | Elastic via target groups |
| Failure tolerance | Low | High (self-healing) |
| Cost | Low | Moderate (ALB + NAT + Multi-AZ) |

**Reflection.** The biggest conceptual jump from Part A to Part B is moving the public entry point from an EC2 instance to a managed load balancer and pushing every compute tier into private subnets. This trades a small amount of simplicity and cost for a large gain in availability and security. The main real-world challenge is cost control: NAT Gateways and ALBs are billed hourly, so they must be deleted when not in use.

---

## 7. Basic Architecture Diagram

![Basic 3-Tier Architecture](diagrams/basic-3-tier-architecture.png)

*Original diagram. Target design for Part A (single-AZ baseline).*

## 8. Production Architecture Diagram

![Production 3-Tier Architecture](diagrams/production-3-tier-architecture.png)

*Original diagram. Target design for Part B (multi-AZ, internet-facing ALB, fully private app/db).*

---

## 9. AWS Screenshots

Screenshots must be **genuine captures from the live AWS Console**. They are organised as:

```
screenshots/
├── basic-architecture/        # VPC, Subnets, Route Tables, IGW, NAT, SG, RDS, running app
└── production-architecture/   # VPC, Private Subnets, ALB, Listeners, Target Groups, Health, SG, RDS, app
```

**Current status:** because the paid 3-tier resources were intentionally **not** provisioned for this submission, console screenshots for the full stack are **not yet included**. Each folder contains a `README.md` with the exact capture checklist. The only genuine live evidence available today is the CLI audit in [`evidence/`](evidence/).

> Screenshots are never fabricated. Capture them from your own console after provisioning, using the checklists provided.

---

## 10. Connectivity Testing

**Status: not executed** — no 3-tier stack was provisioned, so no live end-to-end test was run. The exact test plan to execute after provisioning:

| # | Test | Command / Check | Expected |
|---|------|-----------------|----------|
| 1 | ALB reachable | `curl -I http://<alb-dns>` | `200 OK` |
| 2 | Target health | ALB console → Target Groups → Healthy | All targets healthy |
| 3 | Frontend → Backend | `curl http://<backend-ip>:8080/health` | `200 OK` |
| 4 | Backend → RDS | `nc -zv <rds-endpoint> 3306` | `succeeded` |
| 5 | DB operation | API `POST /items` then `GET /items` | Record persisted |
| 6 | SG restriction | `curl http://<backend-ip>:8080` from internet | Blocked (timeout) |

Genuine results will be pasted here after execution.

---

## 11. Security Best Practices

- **Least-privilege Security Groups** — each tier accepts traffic only from the tier above.
- **Private data tier** — RDS never publicly accessible; app/DB EC2 have no public IPs.
- **Single public entry point** — only the ALB (production) or frontend (basic) is internet-facing.
- **Egress control** — private subnets reach the internet only via NAT.
- **No secrets in code** — DB credentials in AWS Secrets Manager / SSM, never in the repo.
- **Encryption** — TLS at the ALB, encryption at rest for RDS and EBS.
- **Monitoring** — CloudWatch alarms on ALB 5xx, target health, and RDS metrics.

---

## 12. Challenges & Solutions

| Challenge | Solution |
|-----------|----------|
| Existing account had no 3-tier baseline | Documented the gap honestly and provided a reproducible target design instead of fabricating results |
| Cost of NAT/ALB/RDS for a submission | Chose a docs-first, no-paid-resource approach; documented exact provisioning steps |
| Multi-AZ routing complexity | Clear public/private route table separation per AZ |
| Private subnet internet access | NAT Gateway (one per AZ in production) |
| Restricting DB access | SG on RDS allows only the backend SG on the DB port |

---

## 13. Conclusion

This repository delivers a complete, honest, and reproducible 3-tier architecture package: a full CIDR and component design for both basic and production topologies, original diagrams, genuine live-account audit evidence, security best practices, and a testing/connection plan. The production design demonstrates how a basic single-AZ stack evolves into a highly available, secure, multi-AZ architecture with a managed load balancer and a fully private application and data tier.

---

## Repository Structure

```
DevOps-Module-7-Assignment/
├── README.md
├── diagrams/
│   ├── basic-3-tier-architecture.svg / .png
│   └── production-3-tier-architecture.svg / .png
├── screenshots/
│   ├── basic-architecture/README.md
│   └── production-architecture/README.md
└── evidence/
    └── aws-infrastructure-audit.md
```

## How to Reproduce (provisioning outline)

```bash
# 1. Networking
aws ec2 create-vpc --cidr-block 10.30.0.0/16
# create subnets, IGW, NAT, route tables (see CIDR plan above)

# 2. Compute
aws ec2 run-instances ...   # frontend (public), backend (private)

# 3. Database
aws rds create-db-instance --db-instance-identifier app-db --engine postgres \
  --db-instance-class db.t3.micro --allocated-storage 20 --no-publicly-accessible

# 4. Load balancing (production)
aws elbv2 create-load-balancer --name app-alb --scheme internet-facing --subnets <public-a> <public-b>
aws elbv2 create-target-group ...   # then register targets + health checks
```

> Always review AWS pricing before provisioning NAT Gateways, ALBs, or RDS, and tear down idle resources.

## License

MIT — free to reuse with attribution.