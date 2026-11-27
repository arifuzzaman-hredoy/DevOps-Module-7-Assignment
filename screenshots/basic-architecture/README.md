# Basic Architecture — Screenshot Checklist

> These are **genuine AWS Console captures** to be taken from your own account after provisioning the Part A stack. Do **not** fabricate images. Name files meaningfully, e.g. `01-vpc.png`.

Capture each of the following from the AWS Console (ap-southeast-2):

- [ ] `01-vpc.png` — VPC list showing the custom VPC (`10.30.0.0/16`)
- [ ] `02-subnets.png` — Subnets showing public + private app + private DB
- [ ] `03-route-tables.png` — Public RT (→ IGW) and Private RT (→ NAT)
- [ ] `04-internet-gateway.png` — IGW attached to the VPC
- [ ] `05-nat-gateway.png` — NAT Gateway in the public subnet (Active)
- [ ] `06-security-groups.png` — Frontend / Backend / DB SGs and their rules
- [ ] `07-rds.png` — RDS instance, **Publicly accessible = No**
- [ ] `08-running-app.png` — The application responding in a browser

Paste the final images into this folder and reference them from the root `README.md` section 9.