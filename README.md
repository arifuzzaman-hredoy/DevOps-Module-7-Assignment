# AWS 3-Tier Architecture — From Basic to Production-Ready

**Module 7 Assignment · DevOps**
**Author:** Arifuzzaman Hredoy
**Region:** `ap-southeast-2` (Sydney)
**AWS account:** `210041263845`
**Date of deployment:** 29 November 2026

---

## Contents

| Section | What it contains |
|---------|------------------|
| [1. Introduction](#1-introduction) | What a 3-tier architecture is and what this assignment does |
| [2. Part A — Basic 3-Tier](#part-a--basic-3-tier-architecture) | 8 questions, answered from a real deployment |
| [3. Part B — Production-Ready](#part-b--production-ready-3-tier-architecture) | 8 questions, answered from a real deployment |
| [4. Part C — Comparison & Reflection](#part-c--comparison-and-reflection) | 3 questions |
| [5. Architecture diagrams](#5-architecture-diagrams) | Original diagrams for both setups |
| [6. Screenshot index](#6-screenshot-index) | Every console screenshot with its file |
| [7. Infrastructure as code](#7-infrastructure-as-code) | Terraform that built both stacks |
| [8. Cleanup](#8-cleanup) | Proof that paid resources were deleted |

> **This is not a design document.** Both architectures were actually built in a live AWS
> account, tested end to end from a browser, captured with console screenshots, and then
> destroyed. Every IP address, resource ID and test result in this README comes from those
> deployments. The Terraform that built them is in [`infrastructure/`](infrastructure).

---

## 1. Introduction

A **three-tier architecture** splits an application into three layers that can be scaled,
secured and replaced independently:

| Tier | Job | In this project |
|------|-----|-----------------|
| **Presentation** | Serve the user interface to the browser | Nginx on EC2 |
| **Application** | Run the business logic and expose an API | Python Flask on EC2 |
| **Data** | Store and protect persistent data | Amazon RDS for MySQL |

The application used to prove the architecture is a small task manager called **TaskFlow**.
The browser shows a task list, the API stores tasks, and the database keeps them. It is
deliberately simple — the point of the assignment is the network and the security boundary,
not the application code.

Both parts were deployed as **two separate, self-contained Terraform stacks**, one after the
other, so each part has its own independent evidence:

| | Part A | Part B |
|---|---|---|
| VPC CIDR | `10.30.0.0/16` | `10.40.0.0/16` |
| Availability Zones | 1 (plus a second subnet for RDS) | 2, for every tier |
| Entry point | Public EC2 running Nginx | Internet-facing Application Load Balancer |
| Result | Deployed, tested, destroyed | Deployed, tested, destroyed |

---

# Part A — Basic 3-Tier Architecture

**Status: deployed, verified end to end, then destroyed.**
Full evidence: [`evidence/basic-architecture-evidence.md`](evidence/basic-architecture-evidence.md)

### The topology that was built

```text
Internet
   │
   ▼
Internet Gateway  (igw-0edddcd65647c9da6)
   │
   ▼
Public subnet 10.30.1.0/24  (ap-southeast-2a)
   └── Frontend EC2  3.27.69.107   Nginx :80
          │
          ▼
Private app subnet 10.30.2.0/24  (ap-southeast-2a)
   └── Backend EC2  10.30.2.10   Flask :8080
          │
          ▼
Private DB subnets 10.30.3.0/24 (2a) + 10.30.4.0/24 (2c)
   └── Amazon RDS MySQL  taskflow-mysql  :3306
```

---

### A1. What is a three-tier architecture, and why split an application into three tiers?

A three-tier architecture puts the user interface, the application logic and the data store
on separate layers, each with its own network segment and its own security rules.

The reason to split is that the three layers have completely different risk profiles and
different scaling needs:

- The **presentation tier** must be reachable from the internet, but it holds no secrets. If
  it is compromised, an attacker gets a web page.
- The **application tier** holds the business logic and the database credentials. It should
  never be directly reachable from the internet.
- The **data tier** holds the actual records. It should only ever accept connections from
  the application tier, and it should not even have a route to the internet.

If everything sat on one server, a single misconfiguration — one open port, one stolen
credential — would expose all three at once. Splitting them means an attacker who reaches
the frontend still has to cross two more independent boundaries before touching data. That
is the whole argument for the design, and it is what the security groups in A6 enforce.

---

### A2. Plan the VPC. Which CIDR block did you choose, and how did you divide it into subnets?

I used **`10.30.0.0/16`** for the VPC. `10.0.0.0/8` is a private range (RFC 1918), so it can
never be routed on the public internet, and `/16` gives 65,536 addresses — far more than
this project needs, but enough room to carve out clearly separated tiers without ever
thinking about running out.

I split it into four `/24` subnets. A `/24` gives 251 usable addresses per subnet, which is
plenty for a demo and keeps the third octet free as a tier number, so the CIDR itself tells
you which tier a packet belongs to:

| Subnet | CIDR | AZ | Public? | Purpose |
|--------|------|----|---------|---------|
| `taskflow-public-a` | `10.30.1.0/24` | ap-southeast-2a | **yes** | Frontend EC2, NAT Gateway |
| `taskflow-private-app-a` | `10.30.2.0/24` | ap-southeast-2a | no | Backend EC2 |
| `taskflow-private-db-a` | `10.30.3.0/24` | ap-southeast-2a | no | RDS (primary) |
| `taskflow-private-db-c` | `10.30.4.0/24` | ap-southeast-2c | no | RDS (required second AZ) |

There is a second database subnet in `ap-southeast-2c` even though this is a single-AZ
design, because **RDS refuses to create a DB subnet group unless it is given subnets in at
least two Availability Zones**. It is a hard requirement of the service, not a design
choice. The instance itself still runs in one AZ.

Everything was created with Terraform, not by clicking, so the plan is reproducible:
[`infrastructure/basic/main.tf`](infrastructure/basic/main.tf).

**Screenshot:** [`screenshots/basic-architecture/02-vpc.jpeg`](screenshots/basic-architecture/02-vpc.jpeg),
[`03-subnet-public.jpeg`](screenshots/basic-architecture/03-subnet-public.jpeg)

---

### A3. What makes a subnet public or private in AWS?

A subnet is **public** if two things are true:

1. Its route table has a route for `0.0.0.0/0` pointing at an **Internet Gateway**.
2. The resources inside it have a **public IPv4 address** (either auto-assigned or an
   Elastic IP), because the Internet Gateway only performs NAT for addresses it recognises
   as public.

A subnet is **private** if its default route points somewhere else — a NAT Gateway, or
nowhere at all. Instances in a private subnet can still have outbound internet access
through a NAT Gateway, but nothing on the internet can open a connection *to* them, because
they have no public address and no inbound mapping.

In this deployment the difference is visible in two places:

- `taskflow-public-a` has `MapPublicIpOnLaunch = true` and a route to `igw-0edddcd65647c9da6`.
- `taskflow-private-app-a` has `MapPublicIpOnLaunch = false` and a route to `nat-00b75d6918ce8668c`.

The frontend EC2 got the public address `3.27.69.107`. The backend EC2 got only
`10.30.2.10`, which is not reachable from outside the VPC at all — I confirmed that in A8.

**Screenshot:** [`04-route-table-public.jpeg`](screenshots/basic-architecture/04-route-table-public.jpeg)

---

### A4. How does the private application tier reach the internet to install packages?

Through a **NAT Gateway** (`nat-00b75d6918ce8668c`) sitting in the public subnet, with the
Elastic IP `16.178.0.142`.

The backend EC2 has no public IP, so it cannot talk to the internet directly. But its user
data script needs to run `dnf install python3 python3-pip` and `pip install flask pymysql`
during boot. Without egress, the instance would boot with no application on it.

The NAT Gateway solves this asymmetrically:

- **Outbound** — the backend sends a packet to `10.30.2.x`'s default route, which is the NAT
  Gateway. The NAT Gateway rewrites the source address to `16.178.0.142`, forwards it to the
  Internet Gateway, and remembers the translation.
- **Inbound** — the reply comes back to `16.178.0.142` and the NAT Gateway maps it back to
  the backend's private IP. But an unsolicited connection *from* the internet to
  `16.178.0.142:8080` has no matching translation entry, so it is dropped.

That is exactly what is needed: the instance can download packages, but nobody can reach
it. The database subnets deliberately have **no** NAT route at all, so the data tier has no
internet access in either direction.

**Screenshot:** [`06-nat-gateway.jpeg`](screenshots/basic-architecture/06-nat-gateway.jpeg)

---

### A5. Explain the route tables, and why the database subnets have no default route.

Three route tables were created, one per trust level:

| Route table | Routes | Associated subnets |
|-------------|--------|--------------------|
| `taskflow-public-rt` (`rtb-04d4bc0b3ce98139f`) | `0.0.0.0/0 → igw-0edddcd65647c9da6`, `10.30.0.0/16 → local` | public-a |
| `taskflow-private-rt` (`rtb-0c23b7995fcce3146`) | `0.0.0.0/0 → nat-00b75d6918ce8668c`, `10.30.0.0/16 → local` | private-app-a |
| `taskflow-db-rt` (`rtb-01a212a6f9226052c`) | `10.30.0.0/16 → local` **only** | private-db-a, private-db-c |

The database route table is the interesting one. It has **one route and no default route**.
That means:

- The database can talk to anything inside the VPC (`local`), which is how the backend
  reaches it on port 3306.
- Anything addressed outside `10.30.0.0/16` has no matching route, so the packet is dropped
  by the subnet's implicit router. There is no path to the internet, no path through a NAT
  Gateway, and no path to another VPC.

I chose this over "give it a NAT route but block it with a security group" because it is a
structural guarantee rather than a rule that someone can later loosen. A security group
change cannot accidentally give the database internet access, because the network itself
has nowhere to send the packet. Defence in depth: the route table is the first control, the
security group is the second.

**Screenshot:** [`05-route-table-private.jpeg`](screenshots/basic-architecture/05-route-table-private.jpeg)

---

### A6. How did you design the security groups so each tier only accepts traffic from the tier above it?

Each tier got its own security group, and each one references the **security group of the
tier above it** as its source — never a CIDR block:

| Security group | Inbound | Source | Why |
|----------------|---------|--------|-----|
| `taskflow-sg-frontend` (`sg-05c29df82a49ceed0`) | TCP 80, 443 | `0.0.0.0/0` | This is the only public entry point |
| `taskflow-sg-backend` (`sg-0c98c6fa37b30943f`) | TCP 8080 | `sg-05c29df82a49ceed0` | Only the frontend may call the API |
| `taskflow-sg-db` (`sg-0f278471a1cc72f97`) | TCP 3306 | `sg-0c98c6fa37b30943f` | Only the backend may talk to MySQL |

Referencing a security group instead of an IP range matters because AWS evaluates it
against the *identity* of the source instance, not its address. If the backend is replaced
and gets a new private IP, the rule still works. If someone launches an unrelated instance
in the same subnet, it does **not** get access, because it is not a member of the frontend
security group. That is much tighter than writing `10.30.2.0/24`, which would grant access
to anything that happens to land in that subnet.

The result is a strict chain: internet → frontend → backend → database. Each hop is a
separate permission, and no tier can skip a level.

**Screenshots:** [`07-security-group-frontend.jpeg`](screenshots/basic-architecture/07-security-group-frontend.jpeg),
[`08-security-group-backend.jpeg`](screenshots/basic-architecture/08-security-group-backend.jpeg),
[`09-security-group-database.jpeg`](screenshots/basic-architecture/09-security-group-database.jpeg)

---

### A7. How did you deploy RDS so it is not reachable from the internet?

Three settings do the work:

1. **`publicly_accessible = false`** — the instance gets no public endpoint and no public IP.
   The DNS name `taskflow-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com` only resolves
   to a private address inside the VPC.
2. **A DB subnet group in private subnets only** — `taskflow-db-subnets` contains
   `10.30.3.0/24` and `10.30.4.0/24`, neither of which has a route to an Internet Gateway.
3. **A security group that only accepts 3306 from the backend security group** — even from
   inside the VPC, nothing except a member of `sg-0c98c6fa37b30943f` can connect.

The master password is not in the Terraform code, not in the user data script, and not in
the repository. It is generated at apply time and stored as an SSM **SecureString** at
`/taskflow/basic/db-password`. The backend EC2 reads it at boot using its IAM instance role,
which is scoped to `ssm:GetParameter` on `/taskflow/*` only. That way the credential exists
in exactly one place and is never written to disk or to git.

Verified with a TCP connection attempt from outside AWS:

```text
taskflow-mysql...rds.amazonaws.com:3306  ->  closed
```

**Screenshots:** [`12-rds-summary.jpeg`](screenshots/basic-architecture/12-rds-summary.jpeg),
[`13-rds-connectivity.jpeg`](screenshots/basic-architecture/13-rds-connectivity.jpeg)

---

### A8. Prove the basic architecture works end to end. What did you test, and what were the results?

Four tests, each one crossing a different boundary.

**Test 1 — Public entry point → frontend → backend → database**

```text
$ curl -s http://3.27.69.107/api/health
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
```

The frontend Nginx proxies `/api/` to `10.30.2.10:8080`; the API opens a MySQL connection to
RDS and reports `"database":"connected"`. One request therefore proves all three tiers are
alive and wired together.

**Test 2 — frontend → backend, run inside the VPC with SSM Run Command**

```text
=== frontend -> backend private API ===
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
HTTP status: 200
```

**Test 3 — backend → RDS on port 3306**

```text
=== backend -> RDS MySQL 3306 ===
TCP 3306 to RDS: OK
```

**Test 4 — write and read back real data**

```text
POST /api/items {"title":"Provision the custom VPC and subnets"}
=> {"id":1,"status":"created","title":"Provision the custom VPC and subnets"}

POST /api/items {"title":"Harden security groups tier by tier"}
=> {"id":2,"status":"created","title":"Harden security groups tier by tier"}

GET /api/items
=> {"count":2,"items":[
     {"id":2,"title":"Harden security groups tier by tier","created_at":"2026-11-29 04:06:56"},
     {"id":1,"title":"Provision the custom VPC and subnets","created_at":"2026-11-29 04:06:56"}]}
```

A read-back proves the data actually reached MySQL and was not just cached in the API.

**Test 5 — prove the security boundary from outside AWS**

| Target | Port | Result | Expected because |
|--------|------|--------|------------------|
| `3.27.69.107` (frontend public IP) | 80 | **open** | Public entry point |
| `3.27.69.107` | 8080 | closed | Only 80/443 allowed inbound |
| `taskflow-mysql...rds.amazonaws.com` | 3306 | closed | `publicly_accessible = false` |
| `10.30.2.10` (backend private IP) | 8080 | closed | No public IP, no internet route |

The last two rows are the important ones: the backend and the database are genuinely
unreachable from the internet, not just "not documented as reachable".

**Screenshot:** [`01-running-application.jpeg`](screenshots/basic-architecture/01-running-application.jpeg)

---

# Part B — Production-Ready 3-Tier Architecture

**Status: deployed, verified end to end, then destroyed.**
Full evidence: [`evidence/production-architecture-evidence.md`](evidence/production-architecture-evidence.md)

### The topology that was built

```text
Internet
   │
   ▼
Internet Gateway  (igw-06026f9ad584a1824)
   │
   ▼
Application Load Balancer  taskflow-prod-alb  (internet-facing, 2 AZs)
   ├── default  ──► TG: frontend (port 80)  ──► Frontend EC2 × 2
   └── /api/*   ──► TG: backend  (port 8080) ──► Backend EC2 × 2
                                                      │
                                                      ▼
                                      Amazon RDS MySQL  (Multi-AZ)
```

| | Value |
|---|---|
| VPC | `vpc-007c72b61bdaf0f87` · `10.40.0.0/16` |
| Application URL | `http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com` |
| Subnets | 8 (4 per AZ: public, frontend, backend, db) |
| NAT Gateways | 2 (one per AZ) |
| EC2 instances | 4, **none** with a public IP |
| Database | `taskflow-prod-mysql`, Multi-AZ, `publicly_accessible = false` |

---

### B1. What are the single points of failure in the Part A design?

Part A has five, and they are all in the same Availability Zone:

1. **The Availability Zone itself.** `ap-southeast-2a` hosts the frontend, the backend and the
   RDS primary. If that AZ has an outage, the whole application is down.
2. **The single frontend instance.** One EC2 instance means one OS to patch, one process to
   crash, and a reboot is a full outage.
3. **The single backend instance.** Same problem, and it is worse because the frontend has a
   hard-coded private IP for it. Replacing the backend means editing and rebuilding the
   frontend.
4. **The single NAT Gateway.** It is in one AZ; if that AZ fails, the private subnets lose all
   egress.
5. **The single-AZ database.** An AZ failure takes the data with it, and there is no standby
   to fail over to.

Part B removes all five: two AZs, two instances per application tier behind a load balancer,
one NAT Gateway per AZ, and a Multi-AZ database with a synchronous standby.

---

### B2. Why put an Application Load Balancer in front instead of exposing Nginx directly? Why ALB rather than NLB or Classic Load Balancer?

**Why a load balancer at all.** In Part A the frontend EC2 *was* the entry point: its public
IP was the URL, and its security group was open to the world. That has three problems. You
cannot have more than one frontend without a way to distribute traffic. Replacing a failed
instance changes the IP address, so the DNS record or bookmark breaks. And the instance
itself is directly exposed, so every request hits your web server before any filtering
happens.

An ALB fixes all three: it owns a stable DNS name
(`taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com`), it spreads requests across
healthy targets in both AZs, and it removes an unhealthy target from rotation automatically.
The application instances also become private, so the only thing on the internet is the load
balancer's own endpoint.

**Why ALB and not NLB.** A Network Load Balancer operates at layer 4 — it forwards TCP
without understanding HTTP. This design needs *content-based routing*: `/api/*` must go to
the Flask backend and everything else must go to Nginx. That is a layer 7 decision, so it
needs an ALB. An NLB would have required a separate listener per port and could not split
traffic by URL path at all.

**Why ALB and not Classic.** Classic Load Balancers are the previous generation: no
path-based routing, no native target groups, and AWS no longer recommends them for new
HTTP workloads.

**Screenshot:** [`16-alb-details.jpeg`](screenshots/production-architecture/16-alb-details.jpeg)

---

### B3. Explain target groups, health checks, and the path-based routing you configured.

A **target group** is a named list of destinations plus the rules for checking whether each
one is healthy. The load balancer does not know about instances directly — it forwards to a
target group, and the target group decides which instance gets the request.

Two target groups were created:

| Target group | Port | Health check | Registered targets |
|--------------|------|--------------|--------------------|
| `taskflow-prod-tg-frontend` | 80 | `GET /` expects 200 | 2 frontend instances |
| `taskflow-prod-tg-backend` | 8080 | `GET /api/health` expects 200 | 2 backend instances |

The backend health check deliberately points at `/api/health`, which queries MySQL. That
means a backend target is only marked **healthy** if the entire chain — instance → Flask →
RDS — is working. A simpler check like `GET /` would report healthy even with a dead
database, and the load balancer would keep sending traffic to an API that cannot answer.

Health checks run every 15 seconds with a 5-second timeout; two consecutive successes mark a
target healthy, three consecutive failures mark it unhealthy and remove it from rotation.

**Routing rules** on the single HTTP:80 listener:

| Priority | Condition | Action |
|----------|-----------|--------|
| 10 | Path matches `/api/*` | Forward to `taskflow-prod-tg-backend` |
| default | Anything else | Forward to `taskflow-prod-tg-frontend` |

Rules are evaluated in priority order and the first match wins, so `/api/items` goes to the
backend while `/` and `/style.css` go to the frontend. This is why Nginx in Part B does not
proxy anything — the load balancer does the splitting, and each tier only serves its own
kind of request.

Verified in the console and with the API: `GET /` returned the TaskFlow page, and
`GET /api/health` returned the JSON from Flask.

**Screenshots:** [`18-alb-listener-rules.jpeg`](screenshots/production-architecture/18-alb-listener-rules.jpeg),
[`19-tg-frontend-healthy.jpeg`](screenshots/production-architecture/19-tg-frontend-healthy.jpeg),
[`21-tg-backend-healthy.jpeg`](screenshots/production-architecture/21-tg-backend-healthy.jpeg)

---

### B4. How did you make every tier multi-AZ?

By duplicating every tier into `ap-southeast-2a` and `ap-southeast-2c`, and putting a load
balancer in front so the duplication is actually usable.

| Tier | AZ 2a | AZ 2c |
|------|-------|-------|
| Public (ALB + NAT) | `10.40.1.0/24` | `10.40.2.0/24` |
| Frontend | `10.40.11.0/24` | `10.40.12.0/24` |
| Backend | `10.40.21.0/24` | `10.40.22.0/24` |
| Database | `10.40.31.0/24` | `10.40.32.0/24` |

Concretely:

- The **ALB** has nodes in both public subnets, so it survives the loss of one AZ and
  continues accepting connections from the other.
- **Two frontend and two backend instances**, one per AZ, both registered in their target
  groups. The load balancer distributes across all four, and if one AZ disappears the
  remaining targets absorb the traffic.
- **Two NAT Gateways**, one per public subnet, each referenced by the private route table of
  its own AZ.
- **RDS Multi-AZ**, which maintains a synchronous standby in the other AZ.

The subnets are numbered by tier rather than sequentially (`11`/`12` for frontend, `21`/`22`
for backend, `31`/`32` for database) so the CIDR instantly tells you which tier and which AZ
a subnet belongs to. That matters when you are reading a flow log at 2 a.m.

**Screenshots:** [`03-subnets-list.jpeg`](screenshots/production-architecture/03-subnets-list.jpeg),
[`04-subnet-private-frontend.jpeg`](screenshots/production-architecture/04-subnet-private-frontend.jpeg)

---

### B5. Why one NAT Gateway per AZ instead of one shared NAT Gateway?

Because a shared NAT Gateway recreates the single point of failure you just removed
everywhere else.

A NAT Gateway lives in one subnet, in one AZ. If every private subnet in both AZs routes
`0.0.0.0/0` to the same NAT Gateway, then:

- That AZ's failure breaks egress for the *entire* VPC, including the surviving AZ.
- All private traffic from both AZs crosses an AZ boundary to reach it, which adds latency
  and cross-AZ data transfer charges.
- The NAT Gateway itself becomes a throughput bottleneck.

With one per AZ, each private route table points at the NAT Gateway in its own AZ:

| Route table | Default route | Serves |
|-------------|---------------|--------|
| `taskflow-prod-private-rt-a` (`rtb-0b84a144cef80c473`) | `nat-028f20219f90f9b11` (`32.237.67.178`) | frontend-a, backend-a |
| `taskflow-prod-private-rt-c` (`rtb-08f179b2246645e64`) | `nat-065a86e89e7003527` (`52.64.8.104`) | frontend-c, backend-c |

Now an AZ failure only removes that AZ's egress path, and the surviving AZ keeps working with
no cross-AZ hop.

The trade-off is cost: a NAT Gateway is billed per hour, so two of them roughly doubles that
line item. I accepted it because the whole point of Part B is removing single points of
failure, and a single NAT Gateway would have quietly reintroduced one.

**Screenshot:** [`07-nat-gateways.jpeg`](screenshots/production-architecture/07-nat-gateways.jpeg)

---

### B6. How did the security groups change once the ALB was introduced?

The chain gained one link, and the frontend stopped being public.

| Security group | Inbound | Source |
|----------------|---------|--------|
| `taskflow-prod-sg-alb` (`sg-0f79a485bdbedbc1c`) | TCP 80, 443 | `0.0.0.0/0` |
| `taskflow-prod-sg-frontend` (`sg-0ecdd1d0451e668db`) | TCP 80 | `sg-0f79a485bdbedbc1c` — ALB only |
| `taskflow-prod-sg-backend` (`sg-052d1da02c12147e3`) | TCP 8080 | `sg-0f79a485bdbedbc1c` — ALB only |
| `taskflow-prod-sg-db` (`sg-003c67297ab08a08b`) | TCP 3306 | `sg-052d1da02c12147e3` — backend only |

Three things changed compared to Part A:

1. **The internet-facing rule moved up a tier.** In Part A, `sg-frontend` accepted 80/443 from
   `0.0.0.0/0`. In Part B that rule belongs to the ALB security group, and the frontend now
   only accepts traffic from the ALB. The frontend instances have no public IP, so even
   without the security group they would be unreachable — this is the second layer of the
   same control.
2. **The backend now accepts traffic from the ALB, not from the frontend.** In Part A the
   frontend Nginx proxied `/api/` to the backend, so the rule pointed at the frontend
   security group. In Part B the ALB does the path routing, so the backend's source is the
   ALB security group. This is a direct consequence of moving routing from Nginx into the
   load balancer.
3. **A new group was added for the load balancer**, because it is now a distinct trust
   boundary with its own rules.

The database rule is unchanged in principle — still only the backend tier — which is a good
sign that the data tier boundary is stable regardless of how the tiers above it are arranged.

**Screenshots:** [`09-sg-alb-rules.jpeg`](screenshots/production-architecture/09-sg-alb-rules.jpeg),
[`11-sg-frontend-rules.jpeg`](screenshots/production-architecture/11-sg-frontend-rules.jpeg),
[`13-sg-backend-rules.jpeg`](screenshots/production-architecture/13-sg-backend-rules.jpeg),
[`15-sg-database-rules.jpeg`](screenshots/production-architecture/15-sg-database-rules.jpeg)

---

### B7. How does RDS Multi-AZ actually work, and what happens during a failover?

Multi-AZ is **not** a read-scaling feature. It is a availability feature, and it works like
this:

- RDS creates a **standby** instance in a different Availability Zone. In this deployment the
  primary is in `ap-southeast-2c` and the standby in `ap-southeast-2a`.
- Writes go to the primary and are replicated to the standby **synchronously** — the primary
  only acknowledges a commit after the standby has it. That is why failover does not lose
  committed transactions.
- The standby has its own endpoint, but **you cannot connect to it**. There is one DNS name
  (`taskflow-prod-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com`) and RDS repoints it
  during a failover.
- On failure of the primary (AZ outage, instance failure, storage failure, or a manual
  reboot with failover), RDS promotes the standby, updates the DNS record, and the
  application reconnects to the same hostname. Typical failover time is 60–120 seconds.

The important design consequence is that the application must **reconnect**, not hold a
connection forever. If the API kept a single long-lived MySQL connection and never retried,
a failover would leave it permanently broken even though the database came back. In this
project the Flask backend opens a fresh connection per request (`pymysql.connect(...)` inside
the handler), so it picks up the new primary automatically on the next request.

Verified in the console: **Multi-AZ: Yes**, **Secondary Zone: ap-southeast-2a**, and the
Connectivity tab shows **Internet access gateway: Disabled**.

**Screenshots:** [`24-rds-multi-az.jpeg`](screenshots/production-architecture/24-rds-multi-az.jpeg),
[`25-rds-no-public-access.jpeg`](screenshots/production-architecture/25-rds-no-public-access.jpeg)

---

### B8. How did you verify the production environment is healthy and actually serving traffic?

Five checks, from the outside in.

**1. Both target groups fully healthy**

```text
FRONTEND TG                      BACKEND TG
i-0325f218cf98f5c3c  80 healthy   i-0377f15f017b2153e  8080 healthy
i-03ba3651aa6ccfe9f  80 healthy   i-0f1862932010c306f  8080 healthy
```

Four targets, four healthy, zero unhealthy. Because the backend health check queries MySQL,
"backend healthy" also means "the database is reachable".

**2. API through the ALB — proves the `/api/*` rule and the DB path**

```text
$ curl -s http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com/api/health
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
```

**3. Frontend through the ALB — proves the default rule**

```text
GET /  ->  200, 11522 bytes, contains "TaskFlow"
```

**4. Write and read back through the load balancer**

```text
POST /api/items {"title":"Deploy the internet-facing ALB"}
POST /api/items {"title":"Keep every app tier private"}
GET  /api/items  ->  {"count":2, ...}
```

**5. Browser test against the ALB DNS name**

The TaskFlow page loaded over the load balancer and the task list rendered with the two rows
inserted through the API — so the full path Browser → ALB → target group → private EC2 → RDS
worked in a real browser, not just in curl.

**Screenshot:** [`01-running-application.jpeg`](screenshots/production-architecture/01-running-application.jpeg),
[`17-alb-dns-listeners.jpeg`](screenshots/production-architecture/17-alb-dns-listeners.jpeg),
[`20-tg-frontend-targets.jpeg`](screenshots/production-architecture/20-tg-frontend-targets.jpeg),
[`22-tg-backend-targets.jpeg`](screenshots/production-architecture/22-tg-backend-targets.jpeg)

---

# Part C — Comparison and Reflection

### C1. Compare the two architectures across availability, security, cost and operational effort.

| Dimension | Part A — Basic | Part B — Production |
|-----------|----------------|---------------------|
| **Availability Zones** | 1 | 2 |
| **Single points of failure** | 5 (AZ, frontend, backend, NAT, DB) | 0 in the request path |
| **Entry point** | Public EC2 with a public IP | Internet-facing ALB with a stable DNS name |
| **Frontend exposure** | Public subnet, reachable from the internet | Private subnet, reachable only via the ALB |
| **Backend exposure** | Private, reachable from the frontend SG | Private, reachable from the ALB SG |
| **Database** | Single-AZ, no failover | Multi-AZ, automatic failover |
| **Scaling** | Replace one instance by hand | Add a target to a target group |
| **Health checking** | None — a dead instance stays in place | ALB checks every 15s and removes unhealthy targets |
| **Routing** | Nginx proxies `/api/` to a hard-coded IP | ALB path rules, no hard-coded addresses |
| **NAT** | 1 gateway (shared SPOF) | 1 per AZ |
| **Deploy effort** | ~15 minutes, 28 resources | ~25 minutes, 50+ resources |
| **Monthly cost (approx.)** | ~$120 | ~$250 |
| **Recovery from an AZ failure** | Manual rebuild, hours, possible data loss | Automatic, 60–120 seconds, no data loss |

The headline is that Part B roughly **doubles the monthly cost** and buys a jump from
"single server with a database" to "survives the loss of an entire data centre without human
intervention". For a demo that is overkill; for anything with users it is the minimum.

**The most important change is not the load balancer.** It is that the application instances
became private. In Part A the frontend was on the internet; in Part B nothing except the ALB
endpoint is. That single change removes the largest class of attack — direct exploitation of
the web server — and it costs nothing.

---

### C2. Cost analysis — what does each design cost to run, and what did this exercise cost?

Figures below are **approximate on-demand list prices for `ap-southeast-2`**, at the time of
writing, for 730 hours per month. Treat them as order-of-magnitude, not a quote.

**Part A — basic, per month**

| Item | Calculation | Approx. |
|------|-------------|---------|
| NAT Gateway | $0.059/hr | $43 |
| Elastic IP (attached) | $0.005/hr | $4 |
| 2 × t3.micro EC2 | 2 × $0.0132/hr | $19 |
| RDS db.t3.micro, single-AZ | $0.068/hr | $50 |
| EBS gp3, 20 GB | $0.096/GB-month | $2 |
| **Total** | | **≈ $118/month** |

**Part B — production, per month**

| Item | Calculation | Approx. |
|------|-------------|---------|
| 2 × NAT Gateway | 2 × $0.059/hr | $86 |
| 2 × Elastic IP (attached) | 2 × $0.005/hr | $7 |
| Application Load Balancer | $0.0252/hr + LCU | $18+ |
| 4 × t3.micro EC2 | 4 × $0.0132/hr | $39 |
| RDS db.t3.micro, **Multi-AZ** | 2 × $0.068/hr | $100 |
| EBS gp3, 20 GB | $0.096/GB-month | $2 |
| **Total** | | **≈ $252/month** |

**What this exercise actually cost.** Both stacks were destroyed the same day they were
built. With only a few hours of runtime, the real spend was roughly **USD 2–3**, dominated by
NAT Gateway hours and the Multi-AZ RDS instance. The Elastic IPs were released and the
gateways deleted, so nothing continues to bill.

**Where the money goes.** In both designs the database and the NAT Gateway are ~80% of the
bill; the compute is almost free. That changes how you optimise:

- If you need to cut cost on Part B, **do not** start with the instances. Consider a single
  NAT Gateway with an accepted SPOF, or RDS Single-AZ with a read replica, before touching
  the compute.
- A **VPC endpoint for S3/SSM** can remove NAT traffic for package and secret retrieval
  entirely, which is often cheaper than NAT data processing.
- Multi-AZ RDS doubles the database cost but is the last thing you should remove — it is
  buying you the data.

---

### C3. What would you change or add next, and what did you learn?

**What I would add, in order of value:**

1. **Auto Scaling Groups instead of fixed instances.** Right now the target groups contain
   two hand-built instances. An ASG per tier would replace a failed instance automatically
   and scale on CPU or request count. This is the natural next step and would remove the
   last manual recovery step.
2. **HTTPS with an ACM certificate.** The ALB already has a 443 listener defined in the
   security group, but no certificate is attached. Adding ACM + an HTTP→HTTPS redirect is
   about ten lines of Terraform and is non-negotiable for real traffic.
3. **AWS WAF on the ALB.** The load balancer is the ideal place to block SQL injection and
   bad bots before they reach the application.
4. **VPC Flow Logs and ALB access logs.** Right now I proved the security boundary with
   connection tests. Flow logs would give continuous proof and make incident response
   possible.
5. **A private CA or TLS between tiers.** Traffic from the ALB to the backend is plain HTTP
   inside the VPC. That is normal, but mutual TLS would remove the assumption that the VPC
   is trustworthy.
6. **Terraform remote state in S3 + DynamoDB locking.** The state is currently local, which is
   fine for one person and unacceptable for a team.

**What I actually learned:**

- **"Private subnet" is a routing statement, not a security statement.** A subnet is private
  because its route table has nowhere to send internet traffic. The security group is a
  second, independent control. I originally thought of them as the same thing and they are
  not — you want both.
- **Referencing security groups instead of CIDRs is what makes the tiers real.** Writing
  `10.30.2.0/24` as a source would have looked correct and been much weaker, because any
  instance placed in that subnet would inherit access.
- **A health check is a test you design, not a checkbox.** Pointing the backend check at
  `/api/health` instead of `/` means the load balancer only trusts a backend that can reach
  the database. The cheap version of that check would have hidden the most likely failure.
- **Multi-AZ is worthless if the application holds a dead connection.** The database failover
  is automatic, but the client has to reconnect. Connection handling is part of the
  availability design, not an implementation detail.
- **Cost is a design constraint, not an afterthought.** Two NAT Gateways and a Multi-AZ
  database are the right call here, but they are ~75% of the bill. Knowing that before you
  design means you make the trade-off deliberately instead of discovering it on the invoice.
- **Building it beats describing it.** Several things only became obvious once real traffic
  flowed: that Nginx had to stop proxying once the ALB took over routing, that the backend's
  security group source changes when routing moves, and that the vCPU quota (8 in this
  account) is a real limit when you try to run four instances plus an existing server.

---

## 5. Architecture diagrams

Both diagrams were drawn for this assignment (SVG source in [`diagrams/`](diagrams)) and
updated to match the CIDRs and resource names that were actually deployed.

### Part A — Basic 3-Tier

![Part A — Basic 3-Tier Architecture](diagrams/basic-3-tier-architecture.png)

### Part B — Production-Ready 3-Tier

![Part B — Production-Ready 3-Tier Architecture](diagrams/production-3-tier-architecture.png)

---

## 6. Screenshot index

All screenshots were captured from the AWS console of account `210041263845` in
`ap-southeast-2` while each stack was running.

### Part A — basic architecture (14 screenshots)

| # | File | Shows |
|---|------|-------|
| 01 | [`01-running-application.jpeg`](screenshots/basic-architecture/01-running-application.jpeg) | TaskFlow running at `http://3.27.69.107` |
| 02 | [`02-vpc.jpeg`](screenshots/basic-architecture/02-vpc.jpeg) | VPC `taskflow-vpc`, `10.30.0.0/16`, available |
| 03 | [`03-subnet-public.jpeg`](screenshots/basic-architecture/03-subnet-public.jpeg) | Public subnet details, CIDR and AZ |
| 04 | [`04-route-table-public.jpeg`](screenshots/basic-architecture/04-route-table-public.jpeg) | Public route table, `0.0.0.0/0 → IGW` |
| 05 | [`05-route-table-private.jpeg`](screenshots/basic-architecture/05-route-table-private.jpeg) | Private route table, `0.0.0.0/0 → NAT` |
| 06 | [`06-nat-gateway.jpeg`](screenshots/basic-architecture/06-nat-gateway.jpeg) | NAT Gateway with Elastic IP `16.178.0.142` |
| 07 | [`07-security-group-frontend.jpeg`](screenshots/basic-architecture/07-security-group-frontend.jpeg) | Frontend SG, 80/443 from internet |
| 08 | [`08-security-group-backend.jpeg`](screenshots/basic-architecture/08-security-group-backend.jpeg) | Backend SG, 8080 from frontend SG |
| 09 | [`09-security-group-database.jpeg`](screenshots/basic-architecture/09-security-group-database.jpeg) | DB SG, 3306 from backend SG |
| 10 | [`10-ec2-frontend.jpeg`](screenshots/basic-architecture/10-ec2-frontend.jpeg) | Frontend EC2, public IP |
| 11 | [`11-ec2-backend.jpeg`](screenshots/basic-architecture/11-ec2-backend.jpeg) | Backend EC2, private IP only |
| 12 | [`12-rds-summary.jpeg`](screenshots/basic-architecture/12-rds-summary.jpeg) | RDS `taskflow-mysql`, available |
| 13 | [`13-rds-connectivity.jpeg`](screenshots/basic-architecture/13-rds-connectivity.jpeg) | RDS connectivity, not publicly accessible |
| 14 | [`14-rds-configuration.jpeg`](screenshots/basic-architecture/14-rds-configuration.jpeg) | RDS configuration, single-AZ |

### Part B — production architecture (25 screenshots)

| # | File | Shows |
|---|------|-------|
| 01 | [`01-running-application.jpeg`](screenshots/production-architecture/01-running-application.jpeg) | TaskFlow served through the ALB DNS name |
| 02 | [`02-vpc-details.jpeg`](screenshots/production-architecture/02-vpc-details.jpeg) | VPC `taskflow-prod-vpc`, `10.40.0.0/16` |
| 03 | [`03-subnets-list.jpeg`](screenshots/production-architecture/03-subnets-list.jpeg) | All 8 subnets across 2 AZs |
| 04 | [`04-subnet-private-frontend.jpeg`](screenshots/production-architecture/04-subnet-private-frontend.jpeg) | Private frontend subnet `10.40.11.0/24` |
| 05 | [`05-route-table-private-a.jpeg`](screenshots/production-architecture/05-route-table-private-a.jpeg) | Private RT-A → `nat-028f20219f90f9b11` |
| 06 | [`06-route-table-database.jpeg`](screenshots/production-architecture/06-route-table-database.jpeg) | DB RT, `local` route only, no internet |
| 07 | [`07-nat-gateways.jpeg`](screenshots/production-architecture/07-nat-gateways.jpeg) | Two NAT Gateways, one per AZ |
| 08 | [`08-sg-alb.jpeg`](screenshots/production-architecture/08-sg-alb.jpeg) | ALB security group details |
| 09 | [`09-sg-alb-rules.jpeg`](screenshots/production-architecture/09-sg-alb-rules.jpeg) | ALB inbound: HTTPS 443 from `0.0.0.0/0` |
| 10 | [`10-sg-frontend.jpeg`](screenshots/production-architecture/10-sg-frontend.jpeg) | Frontend security group details |
| 11 | [`11-sg-frontend-rules.jpeg`](screenshots/production-architecture/11-sg-frontend-rules.jpeg) | Frontend inbound: 80 from **ALB SG** only |
| 12 | [`12-sg-backend.jpeg`](screenshots/production-architecture/12-sg-backend.jpeg) | Backend security group details |
| 13 | [`13-sg-backend-rules.jpeg`](screenshots/production-architecture/13-sg-backend-rules.jpeg) | Backend inbound: 8080 from **ALB SG** only |
| 14 | [`14-sg-database.jpeg`](screenshots/production-architecture/14-sg-database.jpeg) | Database security group details |
| 15 | [`15-sg-database-rules.jpeg`](screenshots/production-architecture/15-sg-database-rules.jpeg) | DB inbound: 3306 from **backend SG** only |
| 16 | [`16-alb-details.jpeg`](screenshots/production-architecture/16-alb-details.jpeg) | ALB: application, internet-facing, active |
| 17 | [`17-alb-dns-listeners.jpeg`](screenshots/production-architecture/17-alb-dns-listeners.jpeg) | ALB DNS name, ARN, listeners |
| 18 | [`18-alb-listener-rules.jpeg`](screenshots/production-architecture/18-alb-listener-rules.jpeg) | Listener rule: `/api/*` → backend TG |
| 19 | [`19-tg-frontend-healthy.jpeg`](screenshots/production-architecture/19-tg-frontend-healthy.jpeg) | Frontend TG: 2 targets, 2 healthy |
| 20 | [`20-tg-frontend-targets.jpeg`](screenshots/production-architecture/20-tg-frontend-targets.jpeg) | Frontend TG registered targets, port 80 |
| 21 | [`21-tg-backend-healthy.jpeg`](screenshots/production-architecture/21-tg-backend-healthy.jpeg) | Backend TG: 2 targets, 2 healthy |
| 22 | [`22-tg-backend-targets.jpeg`](screenshots/production-architecture/22-tg-backend-targets.jpeg) | Backend TG registered targets, port 8080 |
| 23 | [`23-rds-summary.jpeg`](screenshots/production-architecture/23-rds-summary.jpeg) | RDS `taskflow-prod-mysql`, available |
| 24 | [`24-rds-multi-az.jpeg`](screenshots/production-architecture/24-rds-multi-az.jpeg) | **Multi-AZ: Yes**, secondary zone `ap-southeast-2a` |
| 25 | [`25-rds-no-public-access.jpeg`](screenshots/production-architecture/25-rds-no-public-access.jpeg) | **Internet access gateway: Disabled** |

---

## 7. Infrastructure as code

Both stacks are plain Terraform (AWS provider `~> 5.60`). Nothing was clicked in the console
except reading.

```text
infrastructure/
├── basic/                  # Part A
│   ├── main.tf             # VPC, subnets, IGW, NAT, route tables, SGs, IAM, SSM, RDS, EC2
│   ├── variables.tf
│   ├── outputs.tf
│   ├── versions.tf
│   ├── app/
│   │   ├── backend.py      # Flask API: /api/health, /api/items, /api/info
│   │   └── index.html      # TaskFlow UI
│   └── user_data/
│       ├── frontend.sh.tpl # Nginx + /api/ proxy
│       └── backend.sh.tpl  # Flask + venv, reads DB password from SSM
└── production/             # Part B
    ├── main.tf             # + ALB, 2 target groups, 2 listeners rules, Multi-AZ RDS, NAT per AZ
    ├── variables.tf
    ├── outputs.tf
    ├── versions.tf
    ├── app/
    └── user_data/
```

To rebuild either stack:

```bash
cd infrastructure/basic          # or infrastructure/production
terraform init
terraform apply
terraform output application_url # Part B only
```

To tear it down:

```bash
terraform destroy
```

Key implementation details worth knowing:

- **The database password is never in code.** `random_password` generates it, and it is stored
  in SSM as a `SecureString`. The instance reads it at boot through its IAM role.
- **The IAM role is least-privilege.** `AmazonSSMManagedInstanceCore` for shell access with no
  inbound ports, plus `ssm:GetParameter` on `/taskflow/*` and a KMS decrypt restricted to
  `kms:ViaService = ssm.<region>.amazonaws.com`.
- **No SSH anywhere.** Instances have no key pair and no port 22 rule. Administrative access is
  via SSM Session Manager, which is why the tests in A8 and B8 could be run inside the VPC
  without opening a single inbound port.

---

## 8. Cleanup

Paid resources were destroyed the same day, because a NAT Gateway, an ALB and a Multi-AZ RDS
instance bill by the hour whether or not they are used.

| Stack | Action | Result |
|-------|--------|--------|
| Part A | `terraform destroy -auto-approve` | 28 resources destroyed, including NAT Gateway, EIP, RDS |
| Part B | `terraform destroy -auto-approve` | 50+ resources destroyed, including 2 NAT Gateways, ALB, 2 target groups, Multi-AZ RDS |

Verification after teardown:

```bash
aws ec2 describe-nat-gateways --filter Name=state,Values=available      # none from this project
aws rds describe-db-instances --query "DBInstances[].DBInstanceIdentifier"  # taskflow-* gone
aws elbv2 describe-load-balancers                                        # taskflow-prod-alb gone
aws ec2 describe-addresses                                               # no leftover Elastic IPs
```

Destroy logs are kept in `infrastructure/basic/destroy.log` and
`infrastructure/production/destroy.log` (not committed — see `.gitignore`).

---

## Repository structure

```text
.
├── README.md                                   ← this file
├── diagrams/
│   ├── basic-3-tier-architecture.svg / .png    ← Part A diagram
│   └── production-3-tier-architecture.svg/.png ← Part B diagram
├── evidence/
│   ├── basic-architecture-evidence.md          ← Part A: IDs, CIDRs, tests
│   └── production-architecture-evidence.md     ← Part B: IDs, CIDRs, tests
├── screenshots/
│   ├── basic-architecture/                     ← 14 console screenshots
│   └── production-architecture/                ← 25 console screenshots
├── infrastructure/
│   ├── basic/                                  ← Part A Terraform + app
│   └── production/                             ← Part B Terraform + app
└── LICENSE
```

---

## References

- [Amazon VPC — subnet routing and public/private subnets](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Subnets.html)
- [NAT Gateways](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)
- [Security groups — referencing other security groups](https://docs.aws.amazon.com/vpc/latest/userguide/security-group-rules.html)
- [Application Load Balancer — target groups and health checks](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-target-groups.html)
- [Application Load Balancer — listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/listener-update-rules.html)
- [RDS — Multi-AZ deployments](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.html)
- [Systems Manager Parameter Store — SecureString](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-parameter-store.html)

---

## License

MIT — see [`LICENSE`](LICENSE).
