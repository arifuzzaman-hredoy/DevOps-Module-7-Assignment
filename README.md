# AWS 3-Tier Architecture — From Basic to Production-Ready

**Module 7 Assignment · AWS VPC & 3-Tier Application Deployment**
**Author:** Arifuzzaman Hredoy
**Region:** `ap-southeast-2` (Sydney)
**AWS account:** `210041263845`
**Deployment date:** 29 November 2026

**Repository:** https://github.com/arifuzzaman-hredoy/DevOps-Module-7-Assignment

---

## Contents

| Section | What it covers |
|---------|----------------|
| [1. Introduction](#1-introduction) | The application, the two architectures, and how this assignment was done |
| [2. Part A: Basic 3-Tier Architecture](#part-a-basic-3-tier-architecture) | All 8 questions, answered from a live deployment |
| [3. Part B: Production-Ready 3-Tier Architecture](#part-b-production-ready-3-tier-architecture) | All 8 questions, answered from a live deployment |
| [4. Part C: Comparison and Reflection](#part-c-comparison-and-reflection) | All 3 questions |
| [5. Architecture diagrams](#5-architecture-diagrams) | One original diagram per architecture |
| [6. Screenshots](#6-screenshots) | 39 console screenshots, indexed by question |
| [7. Infrastructure as code](#7-infrastructure-as-code) | The Terraform that built both stacks |
| [8. Cleanup](#8-cleanup) | Proof that the paid resources were deleted |

> **Both architectures were actually built.** Each one was provisioned in a live AWS
> account with Terraform, tested end to end, captured with console screenshots, and then
> destroyed. Every resource ID, IP address and test result in this README comes from those
> deployments — nothing here is a paper design. The Terraform is in
> [`infrastructure/`](infrastructure), and the raw evidence is in
> [`evidence/`](evidence).

---

## 1. Introduction

### The application

The Module 4 application is a **three-tier web application**: a browser frontend, an
application programming interface (API), and a relational database. To make the whole
assignment reproducible from code, I rebuilt that same three-tier shape as a small task
manager called **TaskFlow**:

| Tier | What it does | Technology used here |
|------|--------------|----------------------|
| **Presentation (frontend)** | Serves the web page the user sees | Nginx on Amazon Linux 2023 |
| **Application (backend)** | Runs the business logic and exposes a JSON API | Python Flask on Amazon Linux 2023 |
| **Data (database)** | Stores the records permanently | Amazon RDS for MySQL 8.0 |

The application is deliberately small. The subject of this assignment is the **network and
the security boundary** around the application, not the application code.

### The two architectures

| | **Part A — Basic** | **Part B — Production-ready** |
|---|---|---|
| VPC | `10.30.0.0/16` | `10.40.0.0/16` |
| Availability Zones | 1 (plus a second subnet for RDS) | 2, for every tier |
| Entry point | Public EC2 instance running Nginx | Internet-facing Application Load Balancer |
| Application instances | 1 frontend + 1 backend | 2 frontend + 2 backend, all private |
| Database | Single-AZ | Multi-AZ with automatic failover |
| Result | Deployed, verified, destroyed | Deployed, verified, destroyed |

They were built as **two separate, self-contained Terraform stacks**, one after the other,
so each part has its own independent evidence and its own screenshots.

### How to read this document

Every question from the assignment sheet appears below **word for word as a heading**, with
the answer underneath. Where an answer refers to a screenshot, the file is linked directly
so the marker can check the claim against the console.

---

# Part A: Basic 3-Tier Architecture

**Status:** deployed, verified end to end, then destroyed.
**Full evidence:** [`evidence/basic-architecture-evidence.md`](evidence/basic-architecture-evidence.md)

### The topology that was built

```text
                        Internet
                            │
                            ▼
                 Internet Gateway  igw-0edddcd65647c9da6
                            │
                            ▼
        ┌───────────────────────────────────────────────┐
        │ VPC  taskflow-vpc   10.30.0.0/16              │
        │                                               │
        │  Public subnet  10.30.1.0/24  (2a)            │
        │    ├── Frontend EC2  3.27.69.107  Nginx :80   │
        │    └── NAT Gateway   nat-00b75d6918ce8668c    │
        │              │  (egress only)                 │
        │              ▼                                │
        │  Private app subnet  10.30.2.0/24  (2a)       │
        │    └── Backend EC2  10.30.2.10  Flask :8080   │
        │              │                                │
        │              ▼                                │
        │  Private DB subnets  10.30.3.0/24 (2a)        │
        │                      10.30.4.0/24 (2c)        │
        │    └── Amazon RDS MySQL  taskflow-mysql :3306 │
        └───────────────────────────────────────────────┘
```

---

### A1. What an AWS VPC is and why a custom VPC is needed for the Module 4 three-tier application.

A **Virtual Private Cloud (VPC)** is a logically isolated network inside one AWS Region. It
is the container that holds everything else: you choose its IP address range, you carve that
range into subnets, you attach gateways, and you write the route tables and security rules
that decide what can talk to what. Two VPCs in the same account cannot reach each other
unless you explicitly connect them with peering or a transit gateway, which is exactly the
isolation you want around an application.

Every AWS account gets a **default VPC** so that beginners can launch an instance without
thinking about networking. That convenience is also the problem. The default VPC is flat:

- every subnet has a route to the internet gateway and auto-assigns public IP addresses;
- there is a single main route table shared by all subnets;
- there is no notion of a "private" tier, because there is no subnet without an internet
  route;
- it is shared with everything else in the account, so its address space and its rules are
  not yours to design.

The Module 4 application has three tiers with three completely different exposure
requirements: the frontend must accept traffic from the internet, the backend must accept
traffic only from the frontend, and the database must accept traffic only from the backend
and must not be reachable from the internet at all. A default VPC cannot express that. If I
put the database in a default-VPC subnet, it would sit in a subnet with an internet route
and a public IP on launch, and the only thing standing between it and the internet would be
one security group rule. That is a single point of failure in the security design.

A custom VPC gives me four things the default cannot:

1. **A deliberate CIDR plan** — `10.30.0.0/16`, split into four `/24` subnets, so each tier
   has its own address range that is easy to identify in a log or a flow trace.
2. **Separate route tables per trust level** — the database subnet gets a route table with
   no default route at all, so it physically cannot reach the internet.
3. **Control over public IP assignment** — only the public subnet auto-assigns public IPv4
   addresses; the other three do not.
4. **A clean blast radius** — the whole application lives in one VPC I can name, tag, audit
   and delete as a unit.

I also enabled **DNS support** and **DNS hostnames** on the VPC, because RDS hands out a DNS
endpoint rather than an IP address, and the backend needs to resolve it.

**Screenshots:** [`02-vpc.jpeg`](screenshots/basic-architecture/02-vpc.jpeg)

---

### A2. The difference between public and private subnets, and how you decided which tier goes into which subnet.

A **subnet** is a slice of the VPC's address range that lives in exactly one Availability
Zone. Whether it is "public" or "private" is not a setting on the subnet itself — it is a
consequence of two things:

- **The route table.** A public subnet's route table has a route for `0.0.0.0/0` pointing at
  an **Internet Gateway**. A private subnet's route table points its default route at a
  **NAT Gateway**, or has no default route at all.
- **The address.** A resource in a public subnet needs a public IPv4 address (auto-assigned
  or an Elastic IP), because the Internet Gateway only translates traffic for addresses it
  recognises as public. A resource in a private subnet has only a private address.

So "public" really means *"has a path to the internet gateway and an address the gateway can
translate"*. Remove either half and the subnet stops being public.

I decided placement with one question per tier: **who needs to start a connection to this
tier?**

| Tier | Who connects to it? | Decision | Subnet |
|------|--------------------|----------|--------|
| Frontend | Any browser on the internet | Must be reachable inbound → **public** | `10.30.1.0/24` (2a) |
| Backend | Only the frontend | No inbound from internet, but needs outbound for packages → **private + NAT** | `10.30.2.0/24` (2a) |
| Database | Only the backend | No inbound from internet and no outbound either → **private, local routes only** | `10.30.3.0/24` (2a) and `10.30.4.0/24` (2c) |

That gives four subnets:

| Subnet | CIDR | AZ | Auto-assign public IPv4 | Purpose |
|--------|------|----|--------------------------|---------|
| `taskflow-public-a` | `10.30.1.0/24` | ap-southeast-2a | **yes** | Frontend EC2, NAT Gateway |
| `taskflow-private-app-a` | `10.30.2.0/24` | ap-southeast-2a | no | Backend EC2 |
| `taskflow-private-db-a` | `10.30.3.0/24` | ap-southeast-2a | no | RDS primary |
| `taskflow-private-db-c` | `10.30.4.0/24` | ap-southeast-2c | no | RDS subnet group (second AZ) |

There is a second database subnet in `ap-southeast-2c` even though this is a single-AZ
design, because **RDS will not create a DB subnet group unless it is given subnets in at
least two Availability Zones**. That is a hard requirement of the service. The database
instance itself still runs in one AZ in Part A; the second subnet exists only to satisfy the
subnet group.

Using a `/24` per subnet gives 251 usable addresses, which is far more than this workload
needs, and it keeps the third octet free as a tier number — `10.30.1.x` is always the public
tier, `10.30.2.x` is always the application tier, and so on.

**Screenshots:** [`03-subnet-public.jpeg`](screenshots/basic-architecture/03-subnet-public.jpeg)

---

### A3. What the Internet Gateway does and how Route Tables control traffic flow in the VPC.

#### The Internet Gateway

An **Internet Gateway (IGW)** is a horizontally scaled, redundant, highly available VPC
component that connects a VPC to the internet. It is not an EC2 instance and it has no
bandwidth limit you manage — AWS runs it for you. It is attached to a VPC one-to-one, and it
performs **network address translation** between the public IPv4 address of an instance and
its private IPv4 address, so that a packet leaving the VPC appears to come from the public
address and a reply can find its way back.

Two things surprise people about the IGW:

- **It does not filter anything.** It is not a firewall. Allowing or denying traffic is the
  job of security groups and network ACLs. The IGW's only job is translation and forwarding.
- **Attaching it is not enough.** A subnet becomes public only when its route table points
  at the IGW *and* its resources have public addresses. The gateway is the door; the route
  table is the sign pointing at the door.

In this deployment the gateway is `igw-0edddcd65647c9da6`, attached to `taskflow-vpc`.

#### Route tables

A **route table** is an ordered set of routes, and each route is a pair: *destination CIDR*
→ *target*. Every subnet must be associated with exactly one route table. When a packet
leaves an instance, AWS looks at the route table of that instance's subnet and picks the
route whose destination is the **most specific match** for the packet's destination address
(longest prefix match).

Two rules matter for reading the tables below:

- Every route table automatically contains a **`local` route** for the VPC's own CIDR
  (`10.30.0.0/16`). It cannot be deleted, and it is why instances in different subnets of the
  same VPC can talk to each other without any extra route.
- If no route matches, the packet is dropped. There is no implicit default route.

The three route tables that were created:

| Route table | Destination | Target | Associated subnets |
|-------------|-------------|--------|--------------------|
| `taskflow-public-rt` (`rtb-04d4bc0b3ce98139f`) | `0.0.0.0/0` | `igw-0edddcd65647c9da6` | public-a |
| | `10.30.0.0/16` | `local` | |
| `taskflow-private-rt` (`rtb-0c23b7995fcce3146`) | `0.0.0.0/0` | `nat-00b75d6918ce8668c` | private-app-a |
| | `10.30.0.0/16` | `local` | |
| `taskflow-db-rt` (`rtb-01a212a6f9226052c`) | `10.30.0.0/16` | `local` | private-db-a, private-db-c |

Notice that the database route table has **one route and no default route**. It can reach
the rest of the VPC, and nothing else.

#### How a request actually flows

1. **Browser → frontend.** The browser resolves `3.27.69.107` and sends a packet. It reaches
   the IGW, which translates the destination to the frontend's private address and forwards
   it into `taskflow-public-a` (public route table, `0.0.0.0/0 → IGW`).
2. **Frontend → backend.** Nginx proxies `/api/` to `10.30.2.10:8080`. That destination
   matches the **local** route on every route table, so the packet stays inside the VPC and
   never touches a gateway.
3. **Backend → database.** Flask connects to the RDS endpoint, which resolves to
   `10.30.3.x`. Again the local route handles it.
4. **Backend → internet (package installs).** The destination is a public address, so the
   local route does not match. The most specific match is `0.0.0.0/0 → NAT Gateway`, so the
   packet goes to the NAT Gateway in the public subnet and out through the IGW.

That is the whole design in four lines: the route table decides whether a packet stays
inside, goes out through NAT, or goes out directly.

**Screenshots:** [`04-route-table-public.jpeg`](screenshots/basic-architecture/04-route-table-public.jpeg),
[`05-route-table-private.jpeg`](screenshots/basic-architecture/05-route-table-private.jpeg)

---

### A4. How the Module 4 frontend was deployed in the public subnet.

The frontend is a single EC2 instance running Nginx, launched by Terraform into
`taskflow-public-a`.

| Setting | Value |
|---------|-------|
| AMI | Amazon Linux 2023 (`al2023-ami-2023.*-x86_64`) |
| Instance type | `t3.micro` |
| Subnet | `taskflow-public-a` · `10.30.1.0/24` · ap-southeast-2a |
| Public IPv4 | **assigned** — `3.27.69.107` |
| Security group | `taskflow-sg-frontend` (`sg-05c29df82a49ceed0`) |
| IAM instance profile | `taskflow-ec2-profile` (SSM Session Manager + read the DB secret) |
| SSH key pair | **none** — there is no port 22 rule anywhere |

The instance was not configured by hand. Terraform passes a **user data** script that runs
once at first boot:

1. `dnf install -y nginx`
2. writes the TaskFlow page to `/usr/share/nginx/html/index.html`
3. writes `/etc/nginx/nginx.conf` with two locations:
   - `location /` → serve the static page;
   - `location /api/` → `proxy_pass http://10.30.2.10:8080`, with `X-Real-IP` and
     `X-Forwarded-For` headers so the backend can see the real client address.
4. runs `nginx -t`, then `systemctl enable nginx` and `systemctl restart nginx`.

Terraform also declares the ordering explicitly: the frontend `depends_on` the internet
gateway, the public route table association, and the backend instance. The last one matters
because the Nginx configuration needs the backend's private IP at template time — the
frontend cannot be built before the backend exists.

Because this instance is the public entry point, it is also the only thing in Part A with a
public address. Its security group accepts TCP 80 and 443 from `0.0.0.0/0` and nothing else.

Verification: `curl http://3.27.69.107` returned HTTP 200 with the TaskFlow page, and
`curl http://3.27.69.107/api/health` returned the API's JSON, which proves the proxy hop
works.

**Screenshots:** [`10-ec2-frontend.jpeg`](screenshots/basic-architecture/10-ec2-frontend.jpeg),
[`01-running-application.jpeg`](screenshots/basic-architecture/01-running-application.jpeg)

---

### A5. How the Module 4 backend was deployed in the private subnet.

The backend is a single EC2 instance running a Flask API, launched into
`taskflow-private-app-a` with **no public IP address**.

| Setting | Value |
|---------|-------|
| AMI | Amazon Linux 2023 |
| Instance type | `t3.micro` |
| Subnet | `taskflow-private-app-a` · `10.30.2.0/24` · ap-southeast-2a |
| Private IP | **fixed** at `10.30.2.10` |
| Public IPv4 | **none** |
| Security group | `taskflow-sg-backend` (`sg-0c98c6fa37b30943f`) |
| IAM instance profile | `taskflow-ec2-profile` |

I fixed the private IP with `cidrhost(cidrsubnet(vpc_cidr, 8, 2), 10)` on purpose. The
frontend's Nginx configuration contains `proxy_pass http://<backend-ip>:8080`, and that file
is rendered from a template at boot. If the backend's address changed on every rebuild, the
frontend would have to be rebuilt too. Pinning the address keeps the two tiers decoupled at
the configuration level. (Part B removes this constraint entirely by putting a target group
in front of the backend.)

The user data script does the bootstrap that requires internet access:

1. `dnf install -y python3 python3-pip` and the AWS CLI;
2. writes the Flask application to `/opt/taskflow/app.py`;
3. creates a virtual environment and installs `flask`, `pymysql`, `cryptography`;
4. **fetches the database password from SSM Parameter Store** at boot:
   `aws ssm get-parameter --name /taskflow/basic/db-password --with-decryption`;
5. writes `/etc/taskflow.env` with the DB host, name, user and password, then `chmod 600`;
6. installs a `systemd` unit `taskflow.service` that runs
   `flask --app /opt/taskflow/app.py run --host 0.0.0.0 --port 8080` with `Restart=always`,
   and enables it.

Step 4 is the reason the instance has an IAM role. The role grants
`ssm:GetParameter` on `arn:aws:ssm:...:parameter/taskflow/*` only, plus a `kms:Decrypt`
permission restricted by the condition `kms:ViaService = ssm.ap-southeast-2.amazonaws.com`.
The password is therefore never in the Terraform code, never in the user data, and never in
git — it is generated by `random_password` at apply time and stored as a **SecureString**.

All of that downloading works because the backend's route table sends `0.0.0.0/0` to the NAT
Gateway. Without the NAT Gateway, the instance would boot with no packages and no
application.

Administrative access is through **SSM Session Manager**, not SSH. There is no key pair and
no inbound rule on port 22, so there is no way to reach a shell from the internet even if
someone guesses the instance's address.

Verification: an SSM Run Command executed **inside** the VPC confirmed
`frontend → backend` returned HTTP 200, and a TCP test to RDS on 3306 succeeded.

**Screenshots:** [`11-ec2-backend.jpeg`](screenshots/basic-architecture/11-ec2-backend.jpeg)

---

### A6. How the database (AWS RDS) was deployed in the private subnet, and why it should never be publicly accessible.

The database is an **Amazon RDS for MySQL 8.0** instance created entirely inside the private
tier.

| Setting | Value |
|---------|-------|
| Identifier | `taskflow-mysql` |
| Engine | MySQL 8.0 |
| Class | `db.t3.micro` |
| Storage | 20 GB gp3, autoscaling to 50 GB |
| Subnet group | `taskflow-db-subnets` — `10.30.3.0/24` (2a) + `10.30.4.0/24` (2c) |
| Publicly accessible | **false** |
| Multi-AZ | false (Part A is the single-AZ baseline) |
| Security group | `taskflow-sg-db` (`sg-0f278471a1cc72f97`) — 3306 from the backend SG only |
| Endpoint | `taskflow-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com:3306` |

Three independent controls keep it private, and they are deliberately redundant:

1. **`publicly_accessible = false`.** The instance gets no public endpoint and no public IP.
   Its DNS name resolves only to a private address inside the VPC.
2. **A subnet group made of private subnets.** Both subnets in `taskflow-db-subnets` have a
   route table with no default route, so even if the instance had a public address there
   would be no path to the internet.
3. **A security group that only accepts 3306 from the backend security group.** Inside the
   VPC, only a member of `sg-0c98c6fa37b30943f` can open a connection.

#### Why it should never be publicly accessible

A database is the highest-value asset in a three-tier application: it holds every record the
business owns. Making it publicly reachable changes the threat model in a way that is hard
to overstate.

- **It is scanned continuously.** Public IPv4 space is swept by automated scanners within
  minutes of an address appearing. A public MySQL port will receive login attempts the same
  day, whether or not anyone knows the application exists.
- **The only barrier becomes a password.** MySQL authenticates with a username and password.
  There is no second factor on the wire. One credential leak — a developer's `.env`, a log
  file, a backup, a screenshot — becomes a full data breach rather than a contained incident.
- **It removes every network control you built.** If the port is reachable from the
  internet, the subnet design, the route tables and the security-group chain stop mattering
  for that port; the attacker is talking to the database directly.
- **It enables lateral movement.** A compromised public database is a foothold inside the
  VPC, not just a data loss event.
- **It is a compliance failure.** PCI DSS, HIPAA and most internal security baselines
  require that data stores are not directly reachable from untrusted networks.

The reverse is also true: an application server that is compromised but cannot reach the
database directly is a much smaller incident than one that can.

I also handled the credential properly. The master password is generated by Terraform's
`random_password` (24 characters, no special characters to avoid shell-quoting problems),
stored as an **SSM SecureString** at `/taskflow/basic/db-password`, and read at boot by the
backend through its instance role. It is not in the Terraform variables, not in the user
data script, not in the state output, and not in this repository.

Verification, from a machine outside AWS:

```text
taskflow-mysql.c7qquswkihzb.ap-southeast-2.rds.amazonaws.com:3306  ->  closed
```

The console shows **Publicly accessible: No** and **Multi-AZ: No**.

**Screenshots:** [`12-rds-summary.jpeg`](screenshots/basic-architecture/12-rds-summary.jpeg),
[`13-rds-connectivity.jpeg`](screenshots/basic-architecture/13-rds-connectivity.jpeg),
[`14-rds-configuration.jpeg`](screenshots/basic-architecture/14-rds-configuration.jpeg)

---

### A7. Why a NAT Gateway is needed and what it lets resources in the private subnet do.

The backend instance has no public IP address and its subnet has no route to the internet
gateway. That is exactly what I want for security — but it creates a practical problem: the
instance still needs to **download software** during boot. It has to install Python, pip,
the AWS CLI, Flask and the MySQL driver before it can run the application at all. Without
outbound internet access it would boot as an empty operating system.

A **NAT Gateway** solves this by providing **one-way, outbound-only** internet access.

It is created in the **public** subnet (it needs a route to the internet gateway itself) and
is given an **Elastic IP**, `16.178.0.142`. The private route table then points
`0.0.0.0/0` at the gateway:

```text
taskflow-private-rt
  0.0.0.0/0  ->  nat-00b75d6918ce8668c
```

When the backend connects to a package repository, this happens:

1. The packet leaves the backend with source `10.30.2.10` and some public destination.
2. The route table sends it to the NAT Gateway.
3. The NAT Gateway **rewrites the source address** to its Elastic IP `16.178.0.142`, records
   the translation in its connection table, and forwards the packet to the internet gateway.
4. The reply comes back to `16.178.0.142`, the NAT Gateway looks up the translation, rewrites
   the destination back to `10.30.2.10`, and delivers it.

The asymmetry is the point. Outbound connections work because the NAT Gateway created a
translation entry for them. An **unsolicited inbound** connection from the internet to
`16.178.0.142:8080` has no matching entry, so it is dropped. The instance can reach out; the
internet cannot reach in.

What the private resources can therefore do:

- install and update operating-system packages (`dnf`);
- install Python packages (`pip`);
- call AWS APIs — which is how the backend reads its database password from SSM Parameter
  Store, and how SSM Session Manager reaches the instance without an inbound port;
- send logs or metrics to a monitoring service.

What they cannot do: accept an inbound connection from the internet, or be reached directly
at all.

I deliberately did **not** give the database subnets a NAT route. The database needs no
outbound internet access — RDS is managed by AWS and does not run user package installs — so
its route table contains only the `local` route. That is a stronger guarantee than a
security group, because there is nowhere for an outbound packet to go.

The trade-off is cost: a NAT Gateway is billed per hour plus per gigabyte processed, and it
is the single largest line item in Part A's bill. Part B revisits this and uses one NAT
Gateway per Availability Zone instead of one shared gateway.

**Screenshots:** [`06-nat-gateway.jpeg`](screenshots/basic-architecture/06-nat-gateway.jpeg)

---

### A8. How Security Groups were configured for each tier, and what traffic each tier is allowed to receive.

A **security group** is a stateful virtual firewall attached to an elastic network interface.
"Stateful" means that if a connection is allowed inbound, the reply is automatically allowed
outbound — I do not need a matching egress rule for return traffic. Anything not explicitly
allowed is denied.

I created one security group per tier, and each one accepts traffic **only from the security
group of the tier above it** — never from a CIDR block.

| Tier | Security group | Inbound rule | Source |
|------|----------------|--------------|--------|
| **Frontend** | `taskflow-sg-frontend`<br>`sg-05c29df82a49ceed0` | TCP **80** (HTTP)<br>TCP **443** (HTTPS) | `0.0.0.0/0`<br>`0.0.0.0/0` |
| **Backend** | `taskflow-sg-backend`<br>`sg-0c98c6fa37b30943f` | TCP **8080** (API) | `sg-05c29df82a49ceed0` — frontend SG only |
| **Database** | `taskflow-sg-db`<br>`sg-0f278471a1cc72f97` | TCP **3306** (MySQL) | `sg-0c98c6fa37b30943f` — backend SG only |

Nothing else is allowed inbound. There is no port 22 rule on any tier, because
administrative access is through SSM Session Manager, which is an outbound connection
initiated by the instance's agent.

#### The chain

```text
Internet
   │  80 / 443 from 0.0.0.0/0
   ▼
Frontend SG  ──────────────►  Frontend EC2
   │  8080 from frontend SG
   ▼
Backend SG   ──────────────►  Backend EC2
   │  3306 from backend SG
   ▼
Database SG  ──────────────►  RDS MySQL
```

Each hop is a separate permission. The frontend cannot reach MySQL directly, the database
cannot initiate a connection to the backend, and the internet cannot reach anything past the
frontend.

#### Why a security group reference instead of a CIDR

Writing `10.30.2.0/24` as the source of the database rule would have *looked* correct and
been considerably weaker, for three reasons:

1. **It grants access to the subnet, not the tier.** Any instance launched into
   `10.30.2.0/24` — a debug box, a future service, something an attacker manages to launch —
   would automatically be allowed to connect to the database.
2. **It breaks when addresses change.** Replace the backend and it gets a new private IP; a
   CIDR rule may still work but the intent is lost.
3. **It cannot express "the backend tier" as a concept.** A security group reference is
   evaluated against the *identity* of the source interface, so it follows the tier wherever
   it goes.

#### Egress

All three groups allow all outbound traffic. That is intentional and it is worth being
honest about: the frontend needs to reply to clients, the backend needs the NAT Gateway for
package installs and the database for queries, and the database needs to return results.
Locking egress down further is a good next step, but it has to be done with VPC endpoints so
that package and SSM traffic does not break. I note it in Part C as future work.

The database tier's inbound rule is the strictest in the design, and it is the one that
matters most: only the application tier can open a MySQL connection, and only on 3306.

**Screenshots:** [`07-security-group-frontend.jpeg`](screenshots/basic-architecture/07-security-group-frontend.jpeg),
[`08-security-group-backend.jpeg`](screenshots/basic-architecture/08-security-group-backend.jpeg),
[`09-security-group-database.jpeg`](screenshots/basic-architecture/09-security-group-database.jpeg)

---

# Part B: Production-Ready 3-Tier Architecture

**Status:** deployed, verified end to end, then destroyed.
**Full evidence:** [`evidence/production-architecture-evidence.md`](evidence/production-architecture-evidence.md)

### The topology that was built

```text
                             Internet
                                 │
                                 ▼
                    Internet Gateway  igw-06026f9ad584a1824
                                 │
                                 ▼
        ┌──────────────────────────────────────────────────────────┐
        │ VPC  taskflow-prod-vpc   10.40.0.0/16                    │
        │                                                          │
        │  Public subnets   10.40.1.0/24 (2a) · 10.40.2.0/24 (2c)  │
        │    ├── ALB nodes  taskflow-prod-alb  (internet-facing)   │
        │    └── NAT GW a + NAT GW c                               │
        │                    │                                     │
        │        ┌───────────┴────────────┐                        │
        │        ▼                        ▼                        │
        │  Frontend 10.40.11.0/24   10.40.12.0/24                  │
        │    └── Nginx × 2 (private, no public IP)                 │
        │                                                          │
        │  Backend  10.40.21.0/24   10.40.22.0/24                  │
        │    └── Flask × 2 (private, no public IP)                 │
        │                                                          │
        │  Database 10.40.31.0/24   10.40.32.0/24                  │
        │    └── RDS MySQL Multi-AZ  (primary 2c + standby 2a)     │
        └──────────────────────────────────────────────────────────┘
```

| | Value |
|---|---|
| VPC | `vpc-007c72b61bdaf0f87` · `10.40.0.0/16` |
| Application URL | `http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com` |
| Subnets | 8 — public, frontend, backend and db in each of 2 AZs |
| NAT Gateways | 2 — one per AZ |
| EC2 instances | 4 — **none** with a public IP |
| Load balancer | `taskflow-prod-alb`, internet-facing, 2 target groups |
| Database | `taskflow-prod-mysql`, Multi-AZ, `publicly_accessible = false` |

---

### B1. Why the frontend was moved from the public subnet to a private subnet, and what problems this solves.

In Part A the frontend instance **was** the entry point: its public IP was the application's
URL, and its security group was open to `0.0.0.0/0` on 80 and 443. Moving it into a private
subnet behind a load balancer solves five distinct problems, not just one.

**1. It removes the web server from the internet.**
In Part A, every request from every scanner on the internet hit Nginx directly. Any
vulnerability in Nginx, in a module, or in the application served by it was reachable
without passing anything. In Part B the frontend has no public IP and its security group
accepts port 80 **only from the load balancer's security group**. The internet cannot open a
TCP connection to it at all. An attacker now has to get through the load balancer first,
which is a much smaller and much better-audited attack surface.

**2. It makes horizontal scaling possible.**
A single instance with a public IP can only be scaled *up* — a bigger instance type, which
means downtime. With the frontend private and behind a load balancer, scaling is *out*: add
another instance to the target group and traffic is distributed across both. This deployment
runs two frontend instances, one per Availability Zone.

**3. It removes the instance's IP address from the user's world.**
In Part A, replacing the frontend changed its public IP, which broke bookmarks and any DNS
record pointing at it. In Part B users talk to the ALB's DNS name
(`taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com`), which is stable. Instances
can be replaced, rebuilt or scaled without the URL changing.

**4. It gives the application a health-aware front door.**
The ALB checks every target every 15 seconds and stops sending traffic to an unhealthy one.
Part A had no such mechanism: if the frontend process died, the instance still had a public
IP and users got connection errors until someone noticed.

**5. It centralises the edge concerns.**
TLS termination, HTTP→HTTPS redirects, access logging, WAF rules and sticky sessions all
belong at the load balancer. In Part A each of those would have had to be configured on
every web server individually. In Part B they are configured once, at the edge.

The trade-off is real: Part B has more moving parts (an ALB, two target groups, listener
rules, health checks) and costs more per month. But the security and availability gains are
not marginal — they change what happens when something fails or when someone attacks.

**Screenshots:** [`04-subnet-private-frontend.jpeg`](screenshots/production-architecture/04-subnet-private-frontend.jpeg),
[`10-sg-frontend.jpeg`](screenshots/production-architecture/10-sg-frontend.jpeg)

---

### B2. What AWS Load Balancers are, and the difference between an Application Load Balancer (ALB) and a Network Load Balancer (NLB).

An **Elastic Load Balancer** is a managed service that sits in front of a group of targets and
distributes incoming traffic across them. It gives you four things that a bare EC2 instance
cannot:

- **One stable DNS name** that does not change when instances are replaced;
- **Distribution across Availability Zones**, so the loss of one AZ does not take the
  service down;
- **Health checks**, so unhealthy targets are removed from rotation automatically;
- **TLS termination and connection management** at the edge, instead of on every server.

AWS offers three generations. The two that matter today are ALB and NLB.

| | **Application Load Balancer (ALB)** | **Network Load Balancer (NLB)** |
|---|---|---|
| OSI layer | Layer 7 — understands HTTP and HTTPS | Layer 4 — understands TCP, UDP, TLS |
| Routing decisions | Host header, **URL path**, HTTP header, query string, source IP | IP protocol and port only |
| Target types | Instance, IP, Lambda, container | Instance, IP, Application Load Balancer |
| Address | DNS name (IPs change) | **Static IP per AZ**, can use Elastic IPs |
| Source IP | Client IP is in `X-Forwarded-For` | Client IP is preserved on the packet |
| Protocols | HTTP, HTTPS, HTTP/2, WebSocket | TCP, UDP, TLS, TCP_UDP |
| Typical use | Web apps, microservices, path/host routing | Extreme throughput, non-HTTP protocols, static-IP requirements, TLS passthrough |
| WAF / auth integration | Yes (AWS WAF, Cognito, OIDC) | No (layer 4 cannot inspect HTTP) |
| Latency | Slightly higher (it parses HTTP) | Lowest |

The short version: **ALB is for understanding HTTP; NLB is for moving bytes as fast as
possible.**

**Why I chose ALB for this architecture.** The design needs *content-based routing*: requests
to `/api/*` must go to the Flask backend, and everything else must go to the Nginx frontend.
That is a decision about the **URL path**, which only exists at layer 7. An NLB cannot see a
path — it would forward every request on port 80 to the same target group, and I would have
had to keep the Nginx proxy from Part A or run two listeners on two ports. An ALB expresses
the requirement directly in one listener rule.

ALB is also the right choice for the other production features this application will need
next: an ACM certificate for HTTPS, an HTTP→HTTPS redirect rule, AWS WAF, and host-based
routing if more applications are added later.

An NLB would be the right choice for a different problem: a database proxy, a game server, a
MQTT broker, or any workload that needs a **static IP address** that customers can whitelist,
or millions of connections per second with minimal latency.

The older **Classic Load Balancer** is not considered — it has no target groups, no
path-based routing, and AWS no longer recommends it for new HTTP workloads.

**Screenshots:** [`16-alb-details.jpeg`](screenshots/production-architecture/16-alb-details.jpeg)

---

### B3. How the ALB was set up and where it sits in the architecture.

The load balancer is `taskflow-prod-alb`, created with these settings:

| Setting | Value |
|---------|-------|
| Type | `application` |
| Scheme | **internet-facing** (`internal = false`) |
| Subnets | `10.40.1.0/24` (2a) and `10.40.2.0/24` (2c) — both **public** |
| Security group | `taskflow-prod-sg-alb` (`sg-0f79a485bdbedbc1c`) — 80/443 from `0.0.0.0/0` |
| Listener | HTTP **:80** |
| Default action | forward to `taskflow-prod-tg-frontend` |
| Rule, priority 10 | path `/api/*` → forward to `taskflow-prod-tg-backend` |
| Cross-zone load balancing | enabled (default for ALB) |
| Idle timeout | 60 seconds |
| DNS name | `taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com` |

#### Where it sits

The ALB sits **between the internet gateway and the application tiers**, and it is the only
component in the whole architecture that is reachable from the internet.

```text
Internet
   │
   ▼
Internet Gateway
   │
   ▼
Public subnets (2a + 2c)  ──  ALB nodes  ──  SG: alb (80/443 from 0.0.0.0/0)
   │
   ├── default  ──►  TG frontend :80   ──►  private frontend EC2 × 2
   └── /api/*   ──►  TG backend  :8080 ──►  private backend EC2 × 2
```

It is not "in front of one subnet". AWS places an ALB **node in each subnet you attach**, so
there is a node in `ap-southeast-2a` and a node in `ap-southeast-2c`. A user's DNS lookup
returns both addresses, and if one AZ fails the other node keeps accepting connections. The
nodes then forward to targets in **either** AZ, because cross-zone load balancing is on by
default for ALBs. That is what makes the two-AZ design actually useful: a request entering
in 2a can be served by a frontend in 2c if the 2a frontend is unhealthy.

The ALB's security group is the only one open to the world. The frontend and backend
security groups reference it as their source, so the private instances accept traffic that
arrived through the load balancer and nothing else.

The listener is HTTP only in this deployment. Port 443 is open on the security group to show
where TLS will go, but no certificate is attached yet — adding an ACM certificate plus an
HTTP→HTTPS redirect is listed in Part C as the next step.

**Screenshots:** [`16-alb-details.jpeg`](screenshots/production-architecture/16-alb-details.jpeg),
[`17-alb-dns-listeners.jpeg`](screenshots/production-architecture/17-alb-dns-listeners.jpeg)

---

### B4. What Target Groups are and how they were configured for the application.

A **target group** is a named collection of destinations plus the rules for checking whether
each destination is healthy. It is the layer that decouples the load balancer from the
instances.

The relationship is: **listener rule → target group → targets.** The ALB never forwards to
an instance directly. It evaluates its listener rules, picks a target group, and the target
group picks a healthy target using its own algorithm (round robin by default).

A target group owns:

- the **protocol and port** used to reach its targets;
- the **health check** — path, port, expected status code, interval, timeout, healthy and
  unhealthy thresholds;
- **attributes** such as deregistration delay and stickiness;
- the **registered targets** themselves, which can be instance IDs, IP addresses, Lambda
  functions or containers.

Two target groups were created:

| Target group | Port | Protocol | Health check | Interval / timeout | Thresholds | Targets |
|--------------|------|----------|--------------|--------------------|------------|---------|
| `taskflow-prod-tg-frontend` | 80 | HTTP | `GET /` → expect **200** | 15 s / 5 s | 2 healthy, 3 unhealthy | 2 |
| `taskflow-prod-tg-backend` | 8080 | HTTP | `GET /api/health` → expect **200** | 15 s / 5 s | 2 healthy, 3 unhealthy | 2 |

Both target groups use a **15-second deregistration delay**, so when an instance is removed
from the group the load balancer keeps sending it existing connections for 15 seconds before
cutting them. That is what makes a rolling replacement invisible to users.

#### Why the backend health check goes to `/api/health`

This is the most important configuration decision in the target groups. `/api/health` is not
a static string — the Flask handler opens a connection to MySQL, runs a trivial query, and
only then returns:

```json
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
```

So a backend target is marked **healthy only if the entire chain works**: the instance is up,
Flask is running, the security group allows the connection, the RDS endpoint resolves, and
the database accepts the login.

If I had pointed the health check at `GET /` instead, the backend would report healthy while
the database was down, the load balancer would keep sending it traffic, and every request
would fail with a 500. The health check would have been actively misleading. Designing the
check to touch the dependency is what makes it useful.

The frontend check is `GET /`, which returns the static page. That is appropriate because the
frontend genuinely has no dependency other than Nginx — it serves files and nothing else in
this architecture.

#### Registered targets

| Target group | Instance | Name | Port | State |
|--------------|----------|------|------|-------|
| frontend | `i-0325f218cf98f5c3c` | `taskflow-prod-frontend-1` | 80 | **healthy** |
| frontend | `i-03ba3651aa6ccfe9f` | `taskflow-prod-frontend-2` | 80 | **healthy** |
| backend | `i-0377f15f017b2153e` | `taskflow-prod-backend-1` | 8080 | **healthy** |
| backend | `i-0f1862932010c306f` | `taskflow-prod-backend-2` | 8080 | **healthy** |

Four targets registered, four healthy, zero unhealthy — and because the backend check queries
the database, "backend healthy" is also proof that RDS is reachable from both backend
instances.

**Screenshots:** [`18-alb-listener-rules.jpeg`](screenshots/production-architecture/18-alb-listener-rules.jpeg),
[`19-tg-frontend-healthy.jpeg`](screenshots/production-architecture/19-tg-frontend-healthy.jpeg),
[`20-tg-frontend-targets.jpeg`](screenshots/production-architecture/20-tg-frontend-targets.jpeg),
[`21-tg-backend-healthy.jpeg`](screenshots/production-architecture/21-tg-backend-healthy.jpeg),
[`22-tg-backend-targets.jpeg`](screenshots/production-architecture/22-tg-backend-targets.jpeg)

---

### B5. How the frontend, backend and RDS database were all deployed in private subnets.

Every application and data resource in Part B lives in a subnet with **no route to the
internet gateway** and **no public IP address**. The only public subnets contain the load
balancer nodes and the NAT gateways.

#### The subnet layout

| Tier | AZ `ap-southeast-2a` | AZ `ap-southeast-2c` | Public IP on launch |
|------|----------------------|----------------------|---------------------|
| Edge (ALB + NAT) | `10.40.1.0/24` | `10.40.2.0/24` | yes |
| Frontend | `10.40.11.0/24` | `10.40.12.0/24` | **no** |
| Backend | `10.40.21.0/24` | `10.40.22.0/24` | **no** |
| Database | `10.40.31.0/24` | `10.40.32.0/24` | **no** |

The third octet encodes the tier (`1x` frontend, `2x` backend, `3x` database) and the last
octet encodes the AZ (`x1` for 2a, `x2` for 2c). That convention means a single glance at a
flow log tells you which tier and which AZ a packet belongs to.

#### Route tables — one per trust level and per AZ

| Route table | Default route | Attached subnets |
|-------------|---------------|------------------|
| `taskflow-prod-public-rt` (`rtb-0c19ccf3d012e6dac`) | `igw-06026f9ad584a1824` | public-a, public-c |
| `taskflow-prod-private-rt-a` (`rtb-0b84a144cef80c473`) | `nat-028f20219f90f9b11` | frontend-a, backend-a |
| `taskflow-prod-private-rt-c` (`rtb-08f179b2246645e64`) | `nat-065a86e89e7003527` | frontend-c, backend-c |
| `taskflow-prod-db-rt` (`rtb-054907d040ffbf3fa`) | **none — local only** | db-a, db-c |

The database route table has exactly one route, `10.40.0.0/16 → local`. There is no
`0.0.0.0/0` entry at all, so the data tier has no path to the internet in either direction.

#### The compute tier

Four EC2 instances, all `t3.micro` on Amazon Linux 2023:

- **2 frontend** — one in `10.40.11.0/24`, one in `10.40.12.0/24`, both running Nginx.
  Neither has a public IP. Their security group accepts port 80 only from the ALB security
  group.
- **2 backend** — one in `10.40.21.0/24`, one in `10.40.22.0/24`, both running the Flask API.
  Neither has a public IP. Their security group accepts port 8080 only from the ALB security
  group.

They are launched by Terraform with `count = 2` and an index that selects the AZ, so the
instances are identical except for placement. They have no key pair; administration is via
SSM Session Manager. Their outbound access (package installs, SSM, the SSM parameter read at
boot) goes through the NAT gateway **in their own AZ**, so no private traffic crosses an AZ
boundary.

#### The database tier

`taskflow-prod-mysql` is an RDS for MySQL 8.0 instance in the subnet group
`taskflow-prod-db-subnets`, which contains only `10.40.31.0/24` and `10.40.32.0/24`.

- `publicly_accessible = false` — no public endpoint, no public IP;
- `multi_az = true` — a synchronous standby in the second AZ;
- security group `taskflow-prod-sg-db` accepts 3306 **only** from the backend security group;
- the DB route table has no internet route.

So the database is private in three independent ways: no public address, no internet route,
and no security-group path except from the backend tier.

#### How anything gets installed without public IPs

All four instances still need to download packages at boot. That works because the two
private route tables point at the NAT gateways in the public subnets. The instances can
*initiate* outbound connections; nothing can initiate a connection *to* them.

**Screenshots:** [`02-vpc-details.jpeg`](screenshots/production-architecture/02-vpc-details.jpeg),
[`03-subnets-list.jpeg`](screenshots/production-architecture/03-subnets-list.jpeg),
[`05-route-table-private-a.jpeg`](screenshots/production-architecture/05-route-table-private-a.jpeg),
[`06-route-table-database.jpeg`](screenshots/production-architecture/06-route-table-database.jpeg),
[`07-nat-gateways.jpeg`](screenshots/production-architecture/07-nat-gateways.jpeg)

---

### B6. How the Module 4 application was exposed to users through the ALB/NLB.

Users reach the application through **one DNS name**, which is the only public entry point in
the architecture:

```text
http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com
```

Nothing else has a public address. There is no public IP on any EC2 instance, and the RDS
instance has no public endpoint.

#### The request path

```text
Browser
  │  DNS lookup → ALB node IPs in ap-southeast-2a and ap-southeast-2c
  ▼
Application Load Balancer  (HTTP :80)
  │
  ├── path starts with /api/  →  rule priority 10
  │      →  taskflow-prod-tg-backend  :8080
  │      →  one of the two private backend EC2 instances
  │      →  Flask  →  RDS MySQL
  │
  └── anything else  →  default action
         →  taskflow-prod-tg-frontend  :80
         →  one of the two private frontend EC2 instances
         →  Nginx serves the page
```

The listener has two behaviours:

| Priority | Condition | Action |
|----------|-----------|--------|
| 10 | Path matches `/api/*` | Forward to `taskflow-prod-tg-backend` |
| default | No other rule matched | Forward to `taskflow-prod-tg-frontend` |

Rules are evaluated in priority order and the **first match wins**, so `/api/items` goes to
Flask while `/`, `/index.html` and any static asset go to Nginx.

#### What changed from Part A

In Part A, Nginx proxied `/api/` to the backend. In Part B it does **not** — the load
balancer does the path routing, and Nginx serves only static files. That is a deliberate
simplification: each tier now has exactly one job, and the routing logic exists in one place
instead of being split between a web server config and a load balancer.

It also means the backend no longer needs a fixed private IP. The target group tracks the
instances by ID, so they can be replaced without editing anything.

#### Security along the path

At every hop, the traffic is controlled by a security group:

```text
Internet  ──80/443──►  sg-alb  ──80──►  sg-frontend  ──►  Nginx
                              └──8080──►  sg-backend   ──3306──►  sg-db
```

The ALB is the only group open to the world. The frontend and backend accept traffic only
from the ALB's security group, and the database accepts traffic only from the backend's
security group.

#### Verified in a real browser

Loading the DNS name in a browser rendered the TaskFlow page with the task list populated
from MySQL, so the full path — browser → ALB → target group → private EC2 → RDS → back — was
exercised end to end.

For a real production deployment the next step is to attach an **ACM certificate** to a 443
listener, add an HTTP→HTTPS redirect on port 80, and point a **Route 53 alias record** at the
ALB so users see a branded hostname instead of the AWS-generated one.

**Screenshots:** [`01-running-application.jpeg`](screenshots/production-architecture/01-running-application.jpeg),
[`17-alb-dns-listeners.jpeg`](screenshots/production-architecture/17-alb-dns-listeners.jpeg),
[`18-alb-listener-rules.jpeg`](screenshots/production-architecture/18-alb-listener-rules.jpeg)

---

### B7. How end-to-end connectivity was tested (user → load balancer → frontend → backend → database).

I tested from the outside in, so that each test adds one more hop to the previous one. If a
test fails, the last hop added is the suspect.

| # | Test | What it proves |
|---|------|----------------|
| 1 | Target group health | ALB can reach every instance, and the backend check reaches MySQL |
| 2 | `GET /` through the ALB | DNS, listener, default rule, frontend target group, Nginx |
| 3 | `GET /api/health` through the ALB | `/api/*` rule, backend target group, Flask, **and** the database |
| 4 | `POST` then `GET /api/items` | Data is actually written to and read from MySQL |
| 5 | Browser load of the ALB DNS name | The real user experience, not just curl |

#### Test 1 — target group health

```text
taskflow-prod-tg-frontend    2 targets   2 healthy   0 unhealthy
taskflow-prod-tg-backend     2 targets   2 healthy   0 unhealthy
```

Because the backend health check calls `/api/health`, which queries MySQL, four healthy
targets also mean the database is reachable from both backend instances in both AZs.

#### Test 2 — frontend through the load balancer

```text
GET /  ->  HTTP 200, 11522 bytes, body contains "TaskFlow"
```

This proves the default listener action forwarded to the frontend target group and that
Nginx is serving the page from a private instance.

#### Test 3 — API through the load balancer

```text
$ curl -s http://taskflow-prod-alb-225449103.ap-southeast-2.elb.amazonaws.com/api/health
{"database":"connected","service":"taskflow-api","status":"ok","tier":"application"}
```

This is the single most informative test. The request matched the `/api/*` rule, so it went
to the **backend** target group rather than the frontend; Flask handled it; Flask connected
to RDS; RDS answered. One request crosses the whole architecture.

#### Test 4 — write and read back real data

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

A read-back matters because it proves persistence. A `POST` that returns `201` only proves
the API accepted the request; a subsequent `GET` returning the row proves it reached MySQL
and survived the round trip.

#### Test 5 — browser

The TaskFlow page was loaded from the ALB DNS name in a browser and the two rows inserted in
Test 4 appeared in the list. That confirms the same path works for a real client with a real
HTTP stack, not only for curl.

#### What was **not** reachable

| Target | Result | Why |
|--------|--------|-----|
| Any EC2 instance on port 22 | closed | No key pair, no port 22 rule; admin is via SSM |
| Any EC2 instance on port 8080 from the internet | closed | No public IP; backend SG accepts 8080 only from the ALB SG |
| `taskflow-prod-mysql...:3306` from the internet | closed | `publicly_accessible = false`, no internet route, SG restricted to the backend SG |

The negative results are as important as the positive ones: they show the architecture is not
merely "working", it is working *and* closed.

**Screenshots:** [`01-running-application.jpeg`](screenshots/production-architecture/01-running-application.jpeg),
[`19-tg-frontend-healthy.jpeg`](screenshots/production-architecture/19-tg-frontend-healthy.jpeg),
[`21-tg-backend-healthy.jpeg`](screenshots/production-architecture/21-tg-backend-healthy.jpeg)

---

### B8. The network security best practices applied in this architecture.

The design applies the following controls. Each one is a real setting in the deployed stack,
not a recommendation.

**1. Defence in depth — three independent layers per tier.**
A resource is protected by its **subnet route table**, its **security group**, and (for the
database) the **absence of a public address**. No single mistake removes all three. The
database in particular is private in three separate ways.

**2. Least-privilege security groups, chained by reference.**
Each tier accepts traffic only from the security group of the tier above it. No private-tier
rule uses a CIDR block, so access follows the *identity* of the source, not an address range
that anything could join.

| Security group | Inbound | Source |
|----------------|---------|--------|
| `taskflow-prod-sg-alb` (`sg-0f79a485bdbedbc1c`) | 80, 443 | `0.0.0.0/0` |
| `taskflow-prod-sg-frontend` (`sg-0ecdd1d0451e668db`) | 80 | ALB SG only |
| `taskflow-prod-sg-backend` (`sg-052d1da02c12147e3`) | 8080 | ALB SG only |
| `taskflow-prod-sg-db` (`sg-003c67297ab08a08b`) | 3306 | backend SG only |

**3. Default deny.**
Security groups allow nothing that is not explicitly listed. There is no "allow all" rule on
any private tier, and no rule for SSH anywhere.

**4. Public/private subnet separation with per-tier route tables.**
Only the edge subnets have a route to the internet gateway. The database subnets have no
default route at all.

**5. No public IP addresses on application or data resources.**
All four EC2 instances and the RDS instance are private. The ALB is the only internet-facing
component, which reduces the attack surface to a single, well-audited AWS-managed endpoint.

**6. No SSH — administrative access through SSM Session Manager.**
No key pair is attached to any instance and no security group has a port 22 rule. Access is
granted through IAM, is logged in CloudTrail, and requires no inbound port. This removes
brute-force attacks and leaked-key risk entirely.

**7. Least-privilege IAM for instances.**
The instance role has `AmazonSSMManagedInstanceCore` plus `ssm:GetParameter` scoped to
`arn:aws:ssm:...:parameter/taskflow/*`, and a `kms:Decrypt` permission restricted to
`kms:ViaService = ssm.ap-southeast-2.amazonaws.com`. It cannot read other applications'
parameters and cannot decrypt arbitrary KMS keys.

**8. Secrets never in code.**
The database password is generated at apply time and stored as an SSM **SecureString**. It is
read at boot over TLS by the instance role and written to `/etc/taskflow.env` with mode
`600`. It is not in Terraform variables, not in user data, not in the state output, and not
in git.

**9. One NAT Gateway per Availability Zone.**
Each private route table points at the NAT gateway in its own AZ. This removes a cross-AZ
dependency, avoids cross-AZ data charges for egress, and means an AZ failure does not break
egress for the surviving AZ.

**10. Health checks that validate the dependency.**
The backend target group checks `/api/health`, which queries MySQL. A backend is only
considered healthy if the whole chain to the database works, so the load balancer never
sends traffic to an API that cannot answer.

**11. Separate security groups per tier, not one shared group.**
Four groups, four purposes. A change to the frontend rules cannot accidentally widen the
database rules, and the audit trail in CloudTrail shows which boundary was modified.

**12. Availability as a security property.**
Multi-AZ RDS, two instances per application tier, and an ALB across two AZs mean a single
failure does not become an outage. Availability is part of security: an unavailable service
is a failed service.

#### Honest gaps, and how I would close them

These are deliberate omissions for a time-boxed assignment, not oversights:

| Gap | Why it matters | Fix |
|-----|----------------|-----|
| Egress is `0.0.0.0/0` on every group | A compromised instance can call out to the internet | Add VPC endpoints for S3/SSM/ECR, then restrict egress to those endpoints and the database |
| No HTTPS listener yet | Traffic between user and ALB is plaintext | ACM certificate + 443 listener + HTTP→HTTPS redirect |
| No AWS WAF | The ALB forwards malicious requests to the app | Attach a WAF web ACL with managed rule groups |
| No VPC Flow Logs | No continuous record of accepted/rejected traffic | Enable flow logs to CloudWatch Logs or S3 |
| RDS storage encryption not explicitly enabled | Data at rest relies on account defaults | Set `storage_encrypted = true` (requires a KMS key) |
| Single-day backup retention | Limited point-in-time recovery | Raise `backup_retention_period` and add a final snapshot policy |

**Screenshots:** [`09-sg-alb-rules.jpeg`](screenshots/production-architecture/09-sg-alb-rules.jpeg),
[`11-sg-frontend-rules.jpeg`](screenshots/production-architecture/11-sg-frontend-rules.jpeg),
[`13-sg-backend-rules.jpeg`](screenshots/production-architecture/13-sg-backend-rules.jpeg),
[`15-sg-database-rules.jpeg`](screenshots/production-architecture/15-sg-database-rules.jpeg)

---

# Part C: Comparison and Reflection

### C1. Compare the basic architecture (Class 1) with the production-ready architecture (Class 2) on security, scalability, availability and cost.

| Dimension | **Part A — Basic** | **Part B — Production-ready** |
|-----------|--------------------|-------------------------------|
| **Security — entry point** | Frontend EC2 with a public IP, open 80/443 to the world | Only the ALB is internet-facing; app instances have no public IP |
| **Security — app tiers** | Frontend public, backend private, DB private | Frontend **and** backend private |
| **Security — DB** | Private, 3306 from backend SG only | Private, 3306 from backend SG only, no internet route, Multi-AZ |
| **Security — admin access** | SSM only, no SSH | SSM only, no SSH |
| **Security — edge controls** | None; TLS/WAF would be per-instance | Central point for ACM TLS, WAF, redirects, logging |
| **Scalability — compute** | 1 instance per tier; scale up = downtime | 2 instances per tier; scale out by adding targets |
| **Scalability — routing** | Nginx hard-codes the backend's private IP | Target groups track instances by ID; no hard-coded addresses |
| **Scalability — database** | Single-AZ; scale up only | Multi-AZ; read replicas can be added later |
| **Availability — AZs** | 1 | 2 |
| **Availability — SPOFs** | 5 (AZ, frontend, backend, NAT, DB) | None in the request path |
| **Availability — failure recovery** | Manual rebuild; hours; possible data loss | Automatic: ALB reroutes, RDS fails over in 60–120 s |
| **Availability — health checks** | None | Every 15 s on both tiers; backend check includes the DB |
| **Cost — NAT** | 1 NAT Gateway ≈ $43/mo | 2 NAT Gateways ≈ $86/mo |
| **Cost — compute** | 2 × t3.micro ≈ $19/mo | 4 × t3.micro ≈ $39/mo |
| **Cost — database** | db.t3.micro single-AZ ≈ $50/mo | db.t3.micro Multi-AZ ≈ $100/mo |
| **Cost — load balancer** | none | ≈ $18/mo + LCU |
| **Cost — total (approx.)** | **≈ $118/mo** | **≈ $252/mo** |
| **Operational effort** | ~15 min, 28 resources, simple to reason about | ~25 min, 51 resources, more moving parts to monitor |

#### Security

The gap is not that Part B has more rules — it has *fewer* exposed surfaces. In Part A the
frontend is a public web server; every request from every scanner reaches Nginx. In Part B
nothing except the ALB endpoint is reachable, and the ALB is a managed service with a much
smaller attack surface than an operating system. The application instances accept traffic
only from the ALB security group, so even a misconfigured application cannot be reached
directly.

Part B also creates a place to put edge security. TLS termination, WAF, rate limiting and
access logging are configured once on the load balancer. In Part A each would have to be
installed and maintained on the instance itself.

The one thing Part A does slightly better: it has fewer components, so there is less to
misconfigure. That is a real advantage for a learning environment, and it is why Part A is
the right starting point.

#### Scalability

Part A scales **up**: a bigger instance, which requires a stop/start and therefore downtime.
It also cannot run more than one frontend, because there is nothing to distribute traffic
between them.

Part B scales **out**: add an instance to a target group and the ALB starts sending it
traffic after it passes two health checks. That is a horizontal, zero-downtime operation.
It also removes the hard-coded backend IP from the Nginx configuration, which was the thing
that made Part A fragile — replacing the backend meant rebuilding the frontend.

Neither design auto-scales yet. Part B is *ready* for an Auto Scaling Group; Part A is not,
because there is no load balancer to attach one to.

#### Availability

This is the biggest difference. Part A has five single points of failure, all in one
Availability Zone: the AZ itself, the frontend instance, the backend instance, the NAT
Gateway, and the single-AZ database. Any one of them failing takes the application down, and
recovery is manual.

Part B removes all five: two AZs, two instances per application tier behind a health-checking
load balancer, one NAT Gateway per AZ, and a Multi-AZ database with a synchronous standby.
An AZ failure causes the ALB to stop sending traffic to that AZ's targets, and RDS to fail
over automatically in roughly 60–120 seconds, with no committed transactions lost.

The difference in recovery time is the headline: **hours of manual work versus about two
minutes of automatic failover.**

#### Cost

Part B costs roughly **twice** Part A — about $252/month versus $118/month at list prices.

The increase is concentrated in three places: the second NAT Gateway (+$43), the second pair
of instances (+$20), and Multi-AZ RDS (+$50), plus the ALB (+$18).

What that buys is worth stating plainly: Multi-AZ RDS alone is about 40% of the Part B bill,
and it is the line item that protects the data. Two NAT Gateways are about 34%, and they
protect egress availability. The compute is almost free by comparison.

For a demo, Part B is overkill. For anything with users, the Part A design has an expected
annual downtime measured in days, and the cost of that downtime is usually far higher than
the $130/month difference.

---

### C2. Explain which architecture you would choose for a real production application, and why.

I would choose **Part B — the production-ready architecture** — and I would add the missing
operational pieces before going live.

#### Why Part B

1. **It survives an Availability Zone failure.** AWS explicitly tells customers to design for
   multi-AZ, because single-AZ outages happen. Part A cannot survive one; Part B does so
   automatically, with no human intervention and no data loss.
2. **No application server is reachable from the internet.** This is the single largest
   security improvement, and it costs nothing. A compromised frontend in Part B is contained;
   in Part A it is the front door.
3. **It can scale without downtime.** Adding a target to a target group is a horizontal
   operation. In Part A, scaling means stopping the only instance.
4. **It gives users a stable address.** The ALB DNS name does not change when instances are
   replaced, which makes DNS, certificates and bookmarks stable.
5. **It makes deployments safe.** With a 15-second deregistration delay and health checks, an
   instance can be replaced while the other keeps serving traffic. That is the foundation of
   a zero-downtime deployment pipeline.
6. **It creates the right place for edge controls.** TLS, WAF, redirects and access logs
   belong at the load balancer, and Part B has one.

#### What "production-ready" does and does not mean here

Part B is production-ready **in its network and security design**: private tiers, least
privilege, multi-AZ, health-checked load balancing. It is **not** yet production-ready
operationally, and I would not pretend otherwise. Before real users, I would add:

- **Auto Scaling Groups** per tier, so a failed instance is replaced automatically and the
  fleet scales on CPU or request count;
- **HTTPS** with an ACM certificate, a 443 listener and an HTTP→HTTPS redirect;
- **AWS WAF** on the ALB with the managed rule groups;
- **Backups and point-in-time recovery** with a retention period matched to the RPO, plus a
  tested restore;
- **Observability** — VPC Flow Logs, ALB access logs, CloudWatch alarms on 5XX rate, target
  health and database connections;
- **Remote Terraform state** in S3 with DynamoDB locking, and a CI/CD pipeline instead of
  local applies;
- **Restricted egress** using VPC endpoints, so instances cannot call arbitrary internet
  hosts.

#### When I would choose Part A instead

Part A is the right choice when the requirements genuinely do not justify Part B:

- a **learning environment or demo**, where the point is to see each component clearly;
- an **internal tool** used by a handful of people during business hours, where an hour of
  downtime is annoying rather than expensive;
- a **cost-constrained prototype** that has not yet found product-market fit, where $130/month
  matters more than an SLA;
- a **single-tenant, single-region appliance** where the AZ is not the dominant risk.

The decision rule I would actually use is the **cost of downtime versus the cost of
redundancy**. If an hour of downtime costs more than about $5 — which is true for almost any
customer-facing service — Part B pays for itself immediately. If the application is a demo
that nobody depends on, Part A is honest and sufficient.

The important thing is that the choice is deliberate. Part A is not "wrong"; it is a
single-AZ design being used where a single-AZ design is acceptable. The failure mode to avoid
is running Part A for a real service because nobody did the arithmetic.

---

### C3. Describe at least one challenge you faced (or could face) during these deployments and how you would approach it.

Three challenges came up during the actual deployments. Each one changed how I would
approach the next build.

#### Challenge 1 — The vCPU quota blocked the fourth instance

When Part B tried to launch four `t3.micro` instances, the apply failed with
`VcpuLimitExceeded`. The account's limit was **8 vCPUs** in `ap-southeast-2`, and there was
already an unrelated `t3.small` server running (2 vCPUs). Four `t3.micro` instances at 2
vCPUs each is 8, plus the existing 2, which is 10 — over the limit.

**How I approached it.** First I confirmed the limit rather than guessing, by checking the
error and the running instance inventory. Then I temporarily **stopped** the unrelated
instance (a stopped instance does not consume vCPU quota), completed the deployment, and
restarted it afterwards. The alternative — requesting a quota increase — is the correct
long-term fix but takes time to approve.

**What I would do differently.** Check `Service Quotas` for EC2 vCPUs *before* designing the
instance count, and treat the quota as a design constraint alongside cost. For a repeatable
build I would add a quota check to the pipeline, or use smaller instance types so the design
fits inside a standard limit. The lesson is that "the cloud is elastic" is true only up to
the account's quotas, and quotas are per-account and per-region.

#### Challenge 2 — A transient DNS failure left RDS "tainted" while it was actually healthy

During the Part B apply, Terraform reported:

```text
Error: reading RDS DB Instance: lookup rds.ap-southeast-2.amazonaws.com: no such host
```

Terraform marked the `aws_db_instance` resource as **tainted**, which means the next apply
would have **destroyed and recreated** the database. That is exactly the wrong response to a
transient API/DNS problem — the instance was in fact `available` in the console.

**How I approached it.** I did not re-apply. I verified the real state independently with
`aws rds describe-db-instances`, confirmed the instance was healthy and correctly configured,
and then used `terraform untaint aws_db_instance.main` to tell Terraform the resource was
fine. The next plan showed no changes.

**What I would do differently.** Treat a *read* error as a read error, not as a destroyed
resource. Before acting on a tainted stateful resource, always confirm the actual state in
the console or with the CLI. For databases specifically, I would enable
`deletion_protection` and take a snapshot before any operation that could replace the
instance, so that a misread state cannot become data loss. This is also an argument for
remote state with locking: a transient failure in one operator's session should not be able
to corrupt shared state.

#### Challenge 3 — The ALB and Nginx were both routing `/api/`, and the health check was lying

The first version of Part B kept the Part A Nginx configuration, which proxied `/api/` to the
backend, **and** added an ALB rule sending `/api/*` to the backend target group. The result
was confusing: the request reached the backend correctly, but the frontend was still
configured to proxy traffic it would never receive, and debugging meant reasoning about two
routing layers.

At the same time, the backend target group's health check was `GET /`, which the Flask app
answered with a static response. The target group reported **healthy** even when the database
was unreachable — the check was passing while the application was broken.

**How I approached it.** I made the routing single-layered: Nginx in Part B serves only
static files and has no `/api/` location, while the ALB owns path routing entirely. I then
changed the backend health check to `GET /api/health`, whose handler opens a MySQL
connection before returning 200. That way a target is healthy only if the full chain works.

**What I would do differently.** Decide **one** layer that owns routing, and write it down
before building. Two systems that both claim to route HTTP will eventually disagree, and the
disagreement will be invisible until something fails. For health checks, the rule is: *the
check should fail when the most likely dependency fails.* A check that only proves "the
process is running" is worse than no check, because it creates false confidence.

#### A challenge I expect next — certificate and DNS cutover

The current design uses the AWS-generated ALB DNS name over HTTP. Moving to a real domain
means an ACM certificate, a 443 listener, an HTTP→HTTPS redirect, and a Route 53 alias
record — and each of those has a failure mode (validation stuck in `PENDING`, a redirect loop
between the listener and the application, DNS still cached at the old address).

**How I would approach it.** Add the certificate first and validate it independently, then
add the 443 listener **without** removing HTTP, then add the redirect, then cut DNS over with
a low TTL. Test each step separately so that a failure points at exactly one change. This is
the same principle as the connectivity tests in B7: add one hop at a time, and verify before
adding the next.

---

## 5. Architecture diagrams

Both diagrams were drawn for this assignment. The editable SVG source is in
[`diagrams/`](diagrams), and both have been updated to show the CIDRs and resource names
that were actually deployed.

### Part A — Basic 3-Tier Architecture

![Part A — Basic 3-Tier Architecture](diagrams/basic-3-tier-architecture.png)

*Single Availability Zone. The frontend sits in the public subnet with the NAT Gateway; the
backend and database are private. Arrows show browser → IGW → frontend → backend → RDS, plus
the NAT egress path for package installs.*

### Part B — Production-Ready 3-Tier Architecture

![Part B — Production-Ready 3-Tier Architecture](diagrams/production-3-tier-architecture.png)

*Two Availability Zones. The internet-facing ALB spans both public subnets and routes by
path: `/api/*` to the backend target group, everything else to the frontend target group.
Every application and database subnet is private, with one NAT Gateway per AZ.*

---

## 6. Screenshots

All screenshots were captured from the AWS console of account `210041263845` in
`ap-southeast-2` while each stack was running. Nothing is a stock image or taken from another
account.

### Part A — basic architecture (14 screenshots)

| # | File | Shows | Used in |
|---|------|-------|---------|
| 01 | [`01-running-application.jpeg`](screenshots/basic-architecture/01-running-application.jpeg) | TaskFlow running at `http://3.27.69.107` | A4, A8 |
| 02 | [`02-vpc.jpeg`](screenshots/basic-architecture/02-vpc.jpeg) | VPC `taskflow-vpc`, `10.30.0.0/16`, available | A1 |
| 03 | [`03-subnet-public.jpeg`](screenshots/basic-architecture/03-subnet-public.jpeg) | Public subnet `10.30.1.0/24`, AZ 2a | A2 |
| 04 | [`04-route-table-public.jpeg`](screenshots/basic-architecture/04-route-table-public.jpeg) | Public route table, `0.0.0.0/0 → IGW` | A3 |
| 05 | [`05-route-table-private.jpeg`](screenshots/basic-architecture/05-route-table-private.jpeg) | Private route table, `0.0.0.0/0 → NAT` | A3 |
| 06 | [`06-nat-gateway.jpeg`](screenshots/basic-architecture/06-nat-gateway.jpeg) | NAT Gateway with Elastic IP `16.178.0.142` | A7 |
| 07 | [`07-security-group-frontend.jpeg`](screenshots/basic-architecture/07-security-group-frontend.jpeg) | Frontend SG: 80/443 from `0.0.0.0/0` | A8 |
| 08 | [`08-security-group-backend.jpeg`](screenshots/basic-architecture/08-security-group-backend.jpeg) | Backend SG: 8080 from frontend SG | A8 |
| 09 | [`09-security-group-database.jpeg`](screenshots/basic-architecture/09-security-group-database.jpeg) | Database SG: 3306 from backend SG | A8 |
| 10 | [`10-ec2-frontend.jpeg`](screenshots/basic-architecture/10-ec2-frontend.jpeg) | Frontend EC2, public IP `3.27.69.107` | A4 |
| 11 | [`11-ec2-backend.jpeg`](screenshots/basic-architecture/11-ec2-backend.jpeg) | Backend EC2, private IP `10.30.2.10` only | A5 |
| 12 | [`12-rds-summary.jpeg`](screenshots/basic-architecture/12-rds-summary.jpeg) | RDS `taskflow-mysql`, available | A6 |
| 13 | [`13-rds-connectivity.jpeg`](screenshots/basic-architecture/13-rds-connectivity.jpeg) | RDS connectivity, not publicly accessible | A6 |
| 14 | [`14-rds-configuration.jpeg`](screenshots/basic-architecture/14-rds-configuration.jpeg) | RDS configuration, single-AZ | A6 |

### Part B — production architecture (25 screenshots)

| # | File | Shows | Used in |
|---|------|-------|---------|
| 01 | [`01-running-application.jpeg`](screenshots/production-architecture/01-running-application.jpeg) | TaskFlow served through the ALB DNS name | B6, B7 |
| 02 | [`02-vpc-details.jpeg`](screenshots/production-architecture/02-vpc-details.jpeg) | VPC `taskflow-prod-vpc`, `10.40.0.0/16` | B5 |
| 03 | [`03-subnets-list.jpeg`](screenshots/production-architecture/03-subnets-list.jpeg) | All 8 subnets across 2 AZs | B5 |
| 04 | [`04-subnet-private-frontend.jpeg`](screenshots/production-architecture/04-subnet-private-frontend.jpeg) | Private frontend subnet `10.40.11.0/24` | B1, B5 |
| 05 | [`05-route-table-private-a.jpeg`](screenshots/production-architecture/05-route-table-private-a.jpeg) | Private RT-A → `nat-028f20219f90f9b11` | B5 |
| 06 | [`06-route-table-database.jpeg`](screenshots/production-architecture/06-route-table-database.jpeg) | DB route table, `local` only, no internet | B5 |
| 07 | [`07-nat-gateways.jpeg`](screenshots/production-architecture/07-nat-gateways.jpeg) | Two NAT Gateways, one per AZ | B5 |
| 08 | [`08-sg-alb.jpeg`](screenshots/production-architecture/08-sg-alb.jpeg) | ALB security group details | B8 |
| 09 | [`09-sg-alb-rules.jpeg`](screenshots/production-architecture/09-sg-alb-rules.jpeg) | ALB inbound: 80/443 from `0.0.0.0/0` | B8 |
| 10 | [`10-sg-frontend.jpeg`](screenshots/production-architecture/10-sg-frontend.jpeg) | Frontend security group details | B1 |
| 11 | [`11-sg-frontend-rules.jpeg`](screenshots/production-architecture/11-sg-frontend-rules.jpeg) | Frontend inbound: 80 from **ALB SG** only | B8 |
| 12 | [`12-sg-backend.jpeg`](screenshots/production-architecture/12-sg-backend.jpeg) | Backend security group details | B8 |
| 13 | [`13-sg-backend-rules.jpeg`](screenshots/production-architecture/13-sg-backend-rules.jpeg) | Backend inbound: 8080 from **ALB SG** only | B8 |
| 14 | [`14-sg-database.jpeg`](screenshots/production-architecture/14-sg-database.jpeg) | Database security group details | B8 |
| 15 | [`15-sg-database-rules.jpeg`](screenshots/production-architecture/15-sg-database-rules.jpeg) | DB inbound: 3306 from **backend SG** only | B8 |
| 16 | [`16-alb-details.jpeg`](screenshots/production-architecture/16-alb-details.jpeg) | ALB: application, internet-facing, active | B2, B3 |
| 17 | [`17-alb-dns-listeners.jpeg`](screenshots/production-architecture/17-alb-dns-listeners.jpeg) | ALB DNS name, ARN, listeners | B3, B6 |
| 18 | [`18-alb-listener-rules.jpeg`](screenshots/production-architecture/18-alb-listener-rules.jpeg) | Listener rule: `/api/*` → backend TG | B4, B6 |
| 19 | [`19-tg-frontend-healthy.jpeg`](screenshots/production-architecture/19-tg-frontend-healthy.jpeg) | Frontend TG: 2 targets, 2 healthy | B4, B7 |
| 20 | [`20-tg-frontend-targets.jpeg`](screenshots/production-architecture/20-tg-frontend-targets.jpeg) | Frontend TG targets, port 80 | B4 |
| 21 | [`21-tg-backend-healthy.jpeg`](screenshots/production-architecture/21-tg-backend-healthy.jpeg) | Backend TG: 2 targets, 2 healthy | B4, B7 |
| 22 | [`22-tg-backend-targets.jpeg`](screenshots/production-architecture/22-tg-backend-targets.jpeg) | Backend TG targets, port 8080 | B4 |
| 23 | [`23-rds-summary.jpeg`](screenshots/production-architecture/23-rds-summary.jpeg) | RDS `taskflow-prod-mysql`, available | B5 |
| 24 | [`24-rds-multi-az.jpeg`](screenshots/production-architecture/24-rds-multi-az.jpeg) | **Multi-AZ: Yes**, secondary zone 2a | B5 |
| 25 | [`25-rds-no-public-access.jpeg`](screenshots/production-architecture/25-rds-no-public-access.jpeg) | **Internet access gateway: Disabled** | B5, B8 |

---

## 7. Infrastructure as code

Both stacks are plain Terraform (AWS provider `~> 5.60`). The console was used only for
reading and for screenshots — every resource was created by code.

```text
infrastructure/
├── basic/                      # Part A
│   ├── main.tf                 # VPC, 4 subnets, IGW, NAT, 3 route tables, 3 SGs,
│   │                           # IAM role, SSM SecureString, RDS, 2 EC2 instances
│   ├── variables.tf
│   ├── outputs.tf
│   ├── versions.tf
│   ├── app/
│   │   ├── backend.py          # Flask API: /api/health, /api/items, /api/info
│   │   └── index.html          # TaskFlow UI
│   └── user_data/
│       ├── frontend.sh.tpl     # Nginx + /api/ proxy to the backend
│       └── backend.sh.tpl      # Flask + venv, reads the DB password from SSM
└── production/                 # Part B
    ├── main.tf                 # 8 subnets, 2 NAT gateways, 4 route tables, 4 SGs,
    │                           # ALB, 2 target groups, listener + /api/* rule,
    │                           # Multi-AZ RDS, 2 frontend + 2 backend instances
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
terraform output                 # application_url, instance IDs, DB endpoint
```

To tear it down:

```bash
terraform destroy
```

Implementation details worth knowing:

- **The database password is never in code.** `random_password` generates it, and it is stored
  as an SSM `SecureString`. The instance reads it at boot through its IAM role.
- **The IAM role is least-privilege.** `AmazonSSMManagedInstanceCore` for shell access with no
  inbound ports, plus `ssm:GetParameter` on `/taskflow/*` and a `kms:Decrypt` restricted to
  `kms:ViaService = ssm.<region>.amazonaws.com`.
- **No SSH anywhere.** No key pair, no port 22 rule. Administration is via SSM Session
  Manager, which is why the in-VPC tests could run without opening an inbound port.
- **Part B has no hard-coded IPs.** The frontend target group tracks instances by ID, so
  instances can be replaced without touching configuration.

---

## 8. Cleanup

Paid resources were destroyed the same day, because a NAT Gateway, an ALB and a Multi-AZ RDS
instance bill by the hour whether or not they are used.

| Stack | Action | Result |
|-------|--------|--------|
| Part A | `terraform destroy -auto-approve` | **28 resources destroyed**, including the NAT Gateway, Elastic IP and RDS instance |
| Part B | `terraform destroy -auto-approve` | **51 resources destroyed**, including 2 NAT Gateways, 2 Elastic IPs, the ALB, both target groups and the Multi-AZ RDS instance |

Verification after teardown:

```text
aws ec2 describe-nat-gateways   →  []   (no NAT gateways left)
aws ec2 describe-addresses      →  []   (no Elastic IPs left)
aws elbv2 describe-load-balancers → []  (no load balancers left)
aws rds describe-db-instances   →  []   (no databases left)
aws ec2 describe-vpcs (Project=taskflow) → []  (no project VPCs left)
```

The one pre-existing EC2 instance that was stopped to free vCPU quota was started again
afterwards.

---

## Repository structure

```text
.
├── README.md                                    ← this document
├── diagrams/
│   ├── basic-3-tier-architecture.svg / .png     ← Part A diagram
│   └── production-3-tier-architecture.svg / .png← Part B diagram
├── evidence/
│   ├── basic-architecture-evidence.md           ← Part A: IDs, CIDRs, test output
│   └── production-architecture-evidence.md      ← Part B: IDs, CIDRs, test output
├── screenshots/
│   ├── basic-architecture/                      ← 14 console screenshots
│   └── production-architecture/                 ← 25 console screenshots
├── infrastructure/
│   ├── basic/                                   ← Part A Terraform + application
│   └── production/                              ← Part B Terraform + application
└── LICENSE
```

---

## References

- [Amazon VPC — subnets and routing](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Subnets.html)
- [NAT Gateways](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)
- [Security groups — referencing other security groups](https://docs.aws.amazon.com/vpc/latest/userguide/security-group-rules.html)
- [Application Load Balancer — target groups and health checks](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-target-groups.html)
- [Application Load Balancer — listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/listener-update-rules.html)
- [Compare ALB and NLB](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/what-is-load-balancing.html)
- [RDS — Multi-AZ deployments](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.html)
- [Systems Manager Parameter Store — SecureString](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-parameter-store.html)
- [EC2 instance metadata and IAM roles](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)

---

## License

MIT — see [`LICENSE`](LICENSE).
