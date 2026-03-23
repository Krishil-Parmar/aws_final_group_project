#!/bin/bash
set -e

# ---- Configuration (edit these) ----
S3_BUCKET="taskboard-deploy-<your-student-id>"
DB_HOST="taskboard-db.xxxx.ap-southeast-2.rds.amazonaws.com"
DB_USER="admin"
DB_PASS="<your-rds-password>"
DB_NAME="taskboard"

# ---- Export DB env vars ----
cat >> /etc/environment <<EOF
DB_HOST=$DB_HOST
DB_USER=$DB_USER
DB_PASS=$DB_PASS
DB_NAME=$DB_NAME
SECRET_KEY=$(openssl rand -hex 16)
EOF
source /etc/environment

# ---- Install packages ----
apt-get update -y
apt-get install -y python3-pip python3-venv nginx awscli

# ---- Pull app from S3 ----
mkdir -p /opt/taskboard
aws s3 cp s3://$S3_BUCKET/taskboard-deploy.tar.gz /tmp/
tar -xzf /tmp/taskboard-deploy.tar.gz -C /opt/taskboard

# ---- Python setup ----
cd /opt/taskboard
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt

# ---- Nginx config ----
cp /opt/taskboard/nginx.conf /etc/nginx/sites-available/taskboard
ln -sf /etc/nginx/sites-available/taskboard /etc/nginx/sites-enabled/default
nginx -t && systemctl restart nginx

# ---- Gunicorn systemd service ----
cat > /etc/systemd/system/taskboard.service <<UNIT
[Unit]
Description=TaskBoard Flask API
After=network.target

[Service]
WorkingDirectory=/opt/taskboard
EnvironmentFile=/etc/environment
ExecStart=/opt/taskboard/venv/bin/gunicorn -w 2 -b 127.0.0.1:5000 app:app
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable taskboard
systemctl start taskboard
