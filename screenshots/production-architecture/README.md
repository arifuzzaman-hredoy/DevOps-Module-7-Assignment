# Production Architecture — Screenshot Checklist

> These are **genuine AWS Console captures** to be taken from your own account after provisioning the Part B stack. Do **not** fabricate images. Name files meaningfully, e.g. `01-vpc.png`.

Capture each of the following from the AWS Console (ap-southeast-2):

- [ ] `01-vpc.png` — Custom VPC (`10.30.0.0/16`)
- [ ] `02-private-subnets.png` — Private frontend/backend/DB subnets across AZ 2a + 2c
- [ ] `03-alb.png` — Internet-facing Application Load Balancer (2 AZs)
- [ ] `04-alb-listeners.png` — HTTP listener + forwarding rule
- [ ] `05-target-groups.png` — Target Groups A (frontend) and B (backend)
- [ ] `06-target-health.png` — Targets shown **Healthy**
- [ ] `07-security-groups.png` — ALB / Frontend / Backend / DB SGs
- [ ] `08-rds.png` — RDS Multi-AZ, **Publicly accessible = No**
- [ ] `09-running-app.png` — App reachable via the ALB DNS name

Paste the final images into this folder and reference them from the root `README.md` section 9.