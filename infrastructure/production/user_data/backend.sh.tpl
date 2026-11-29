#!/bin/bash
set -euxo pipefail

# ---------------------------------------------------------------------------
# Backend tier (private subnet): Flask API + MySQL client driver
# ---------------------------------------------------------------------------
dnf install -y python3 python3-pip
command -v aws >/dev/null 2>&1 || dnf install -y awscli-2 || dnf install -y awscli

mkdir -p /opt/taskflow
cat > /opt/taskflow/app.py <<'PYEOF'
${app_py}
PYEOF

python3 -m venv /opt/taskflow/venv
/opt/taskflow/venv/bin/pip install --upgrade pip
/opt/taskflow/venv/bin/pip install flask pymysql cryptography

# The DB password is never stored in Terraform state output or user data:
# it is read at boot from an encrypted SSM parameter using the instance role.
DB_PASS=$(aws ssm get-parameter \
  --name "${ssm_param}" \
  --with-decryption \
  --query Parameter.Value \
  --output text \
  --region "${aws_region}")

cat > /etc/taskflow.env <<ENVEOF
DB_HOST=${db_host}
DB_NAME=${db_name}
DB_USER=${db_user}
DB_PASS=$DB_PASS
ENVEOF
chmod 600 /etc/taskflow.env

cat > /etc/systemd/system/taskflow.service <<'UNITEOF'
[Unit]
Description=TaskFlow backend API
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/taskflow.env
ExecStart=/opt/taskflow/venv/bin/python -m flask --app /opt/taskflow/app.py run --host 0.0.0.0 --port 8080
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNITEOF

systemctl daemon-reload
systemctl enable --now taskflow
