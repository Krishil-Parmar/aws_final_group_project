# TaskBoard — Simplified Airtasker Clone on AWS

A minimal job-posting web app built with **Flask**, **Jinja2**, and **Bootstrap 5**, deployed on a production-grade AWS architecture with VPC, ALB, Auto Scaling, and RDS Multi-AZ.

---

## Table of Contents

1. [Project Structure](#1-project-structure)
2. [Database Schema](#2-database-schema)
3. [Application Code](#3-application-code)
4. [Local Development](#4-local-development)
5. [AWS Deployment Guide](#5-aws-deployment-guide)
6. [Mandatory Testing](#6-mandatory-testing)
7. [Marking Rubric Checklist](#7-marking-rubric-checklist)

---

## 1. Project Structure

```
taskboard/
├── app.py                      # Flask app (routes, DB, rendering)
├── requirements.txt            # Python dependencies
├── nginx.conf                  # Nginx reverse proxy config
├── templates/
│   ├── base.html               # Shared layout (navbar, Bootstrap CDN)
│   ├── home.html               # Browse jobs page
│   └── post.html               # Post a job form
├── deploy/
│   ├── userdata.sh             # EC2 bootstrap script (Launch Template)
│   └── schema.sql              # MySQL table + seed data
└── README.md
```

That's it. No frontend build step. No separate API. No JavaScript framework. Flask renders HTML directly, nginx proxies traffic from port 80 to Gunicorn.

---

## 2. Database Schema

### `deploy/schema.sql`

```sql
CREATE DATABASE IF NOT EXISTS taskboard;
USE taskboard;

CREATE TABLE jobs (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    title       VARCHAR(150)    NOT NULL,
    description TEXT            NOT NULL,
    budget      DECIMAL(10, 2)  NOT NULL,
    category    VARCHAR(50)     NOT NULL,
    posted_by   VARCHAR(100)    NOT NULL,
    created_at  TIMESTAMP       DEFAULT CURRENT_TIMESTAMP
);

-- Seed data so the app is never empty during demo
INSERT INTO jobs (title, description, budget, category, posted_by) VALUES
('Fix leaking kitchen tap', 'Need a plumber to fix a dripping tap in the kitchen. Standard mixer tap.', 80.00, 'Home Repairs', 'Alice'),
('Move a single bed frame', 'Need help moving a single bed frame from Surry Hills to Newtown. Ground floor both ends.', 50.00, 'Moving', 'Bob'),
('Assemble IKEA bookshelf', 'BILLY bookshelf, still in box. Tools provided.', 40.00, 'Assembly', 'Charlie');
```

---

## 3. Application Code

### `requirements.txt`

```
flask==3.1.1
pymysql==1.1.1
gunicorn==23.0.0
```

Three dependencies. That's the entire backend.

---

### `app.py`

```python
import os
import pymysql
from flask import Flask, render_template, request, redirect, url_for, flash, jsonify

app = Flask(__name__)
app.secret_key = os.environ.get("SECRET_KEY", "taskboard-dev-key")


# -----------------------------------------------------------------
# Database helper
# -----------------------------------------------------------------
def get_db():
    return pymysql.connect(
        host=os.environ["DB_HOST"],
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASS"],
        database=os.environ["DB_NAME"],
        cursorclass=pymysql.cursors.DictCursor,
    )


# -----------------------------------------------------------------
# Health check — ALB hits this every 30s. Must return 200.
# -----------------------------------------------------------------
@app.route("/health")
def health():
    try:
        conn = get_db()
        conn.ping()
        conn.close()
        return jsonify({"status": "healthy"}), 200
    except Exception as e:
        return jsonify({"status": "unhealthy", "error": str(e)}), 500


# -----------------------------------------------------------------
# Home — list all jobs
# -----------------------------------------------------------------
@app.route("/")
def home():
    conn = get_db()
    with conn.cursor() as cur:
        cur.execute("SELECT * FROM jobs ORDER BY created_at DESC")
        jobs = cur.fetchall()
    conn.close()
    return render_template("home.html", jobs=jobs)


# -----------------------------------------------------------------
# Post a job — form + handler
# -----------------------------------------------------------------
@app.route("/post", methods=["GET", "POST"])
def post_job():
    if request.method == "POST":
        title = request.form.get("title", "").strip()
        description = request.form.get("description", "").strip()
        budget = request.form.get("budget", "").strip()
        category = request.form.get("category", "").strip()
        posted_by = request.form.get("posted_by", "").strip()

        # Basic validation
        if not all([title, description, budget, category, posted_by]):
            flash("All fields are required.", "danger")
            return render_template("post.html")

        try:
            budget_val = float(budget)
        except ValueError:
            flash("Budget must be a number.", "danger")
            return render_template("post.html")

        conn = get_db()
        with conn.cursor() as cur:
            cur.execute(
                "INSERT INTO jobs (title, description, budget, category, posted_by) "
                "VALUES (%s, %s, %s, %s, %s)",
                (title, description, budget_val, category, posted_by),
            )
            conn.commit()
        conn.close()

        flash("Job posted successfully!", "success")
        return redirect(url_for("home"))

    return render_template("post.html")


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=True)
```

---

### `templates/base.html`

Shared layout. Bootstrap 5 via CDN — zero CSS to write.

```html
<!DOCTYPE html>
<html lang="en" data-bs-theme="light">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>TaskBoard{% block title_suffix %}{% endblock %}</title>
    <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css"
          rel="stylesheet">
    <style>
        body { background-color: #f8f9fa; }
        .card-hover:hover { box-shadow: 0 4px 12px rgba(0,0,0,.08); transition: box-shadow .2s; }
        .hero-gradient {
            background: linear-gradient(135deg, #2563eb 0%, #7c3aed 100%);
            color: white;
        }
    </style>
</head>
<body>

<!-- Navbar -->
<nav class="navbar navbar-expand-md bg-white border-bottom shadow-sm">
    <div class="container">
        <a class="navbar-brand fw-bold" href="/">
            <span class="text-primary">Task</span>Board
        </a>
        <div class="d-flex gap-2">
            <a href="/" class="btn btn-outline-secondary btn-sm">Browse Jobs</a>
            <a href="/post" class="btn btn-primary btn-sm">Post a Job</a>
        </div>
    </div>
</nav>

<!-- Flash messages -->
<div class="container mt-3">
    {% with messages = get_flashed_messages(with_categories=true) %}
    {% if messages %}
        {% for category, message in messages %}
        <div class="alert alert-{{ category }} alert-dismissible fade show" role="alert">
            {{ message }}
            <button type="button" class="btn-close" data-bs-dismiss="alert"></button>
        </div>
        {% endfor %}
    {% endif %}
    {% endwith %}
</div>

<!-- Page content -->
{% block content %}{% endblock %}

<script src="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/js/bootstrap.bundle.min.js"></script>
</body>
</html>
```

---

### `templates/home.html`

```html
{% extends "base.html" %}

{% block content %}
<!-- Hero banner -->
<div class="hero-gradient py-5 mb-4">
    <div class="container text-center">
        <h1 class="fw-bold mb-2">Get things done</h1>
        <p class="lead mb-0 opacity-75">Post a job or find one near you</p>
    </div>
</div>

<div class="container pb-5">
    {% if jobs %}
    <div class="row g-3">
        {% for job in jobs %}
        <div class="col-12 col-md-6 col-lg-4">
            <div class="card h-100 border card-hover">
                <div class="card-body d-flex flex-column">
                    <!-- Category badge + budget -->
                    <div class="d-flex justify-content-between align-items-start mb-2">
                        <span class="badge bg-primary-subtle text-primary-emphasis rounded-pill">
                            {{ job.category }}
                        </span>
                        <span class="fw-bold text-success fs-5">
                            ${{ "%.0f"|format(job.budget) }}
                        </span>
                    </div>

                    <!-- Title -->
                    <h6 class="card-title fw-semibold mb-1">{{ job.title }}</h6>

                    <!-- Description -->
                    <p class="card-text text-body-secondary small flex-grow-1">
                        {{ job.description[:120] }}{% if job.description|length > 120 %}...{% endif %}
                    </p>

                    <!-- Footer -->
                    <div class="d-flex justify-content-between text-body-tertiary small mt-2 pt-2 border-top">
                        <span>{{ job.posted_by }}</span>
                        <span>{{ job.created_at.strftime('%d %b %Y') }}</span>
                    </div>
                </div>
            </div>
        </div>
        {% endfor %}
    </div>
    {% else %}
    <div class="text-center py-5 text-body-secondary">
        <h5>No jobs posted yet</h5>
        <p>Be the first — <a href="/post">post a job</a>.</p>
    </div>
    {% endif %}
</div>
{% endblock %}
```

---

### `templates/post.html`

```html
{% extends "base.html" %}
{% block title_suffix %} — Post a Job{% endblock %}

{% block content %}
<div class="container py-4">
    <div class="row justify-content-center">
        <div class="col-12 col-md-8 col-lg-6">

            <h3 class="fw-bold mb-4">Post a new job</h3>

            <form method="POST" action="/post">
                <div class="mb-3">
                    <label for="title" class="form-label">Job title</label>
                    <input type="text" class="form-control" id="title" name="title"
                           placeholder="e.g. Fix leaking kitchen tap" required>
                </div>

                <div class="mb-3">
                    <label for="description" class="form-label">Description</label>
                    <textarea class="form-control" id="description" name="description"
                              rows="4" placeholder="Describe what needs to be done..." required></textarea>
                </div>

                <div class="mb-3">
                    <label for="budget" class="form-label">Budget (AUD)</label>
                    <div class="input-group">
                        <span class="input-group-text">$</span>
                        <input type="number" class="form-control" id="budget" name="budget"
                               min="1" step="1" placeholder="50" required>
                    </div>
                </div>

                <div class="mb-3">
                    <label for="category" class="form-label">Category</label>
                    <select class="form-select" id="category" name="category" required>
                        <option value="Home Repairs">Home Repairs</option>
                        <option value="Moving">Moving</option>
                        <option value="Assembly">Assembly</option>
                        <option value="Cleaning">Cleaning</option>
                        <option value="Delivery">Delivery</option>
                        <option value="Gardening">Gardening</option>
                        <option value="Other">Other</option>
                    </select>
                </div>

                <div class="mb-4">
                    <label for="posted_by" class="form-label">Your name</label>
                    <input type="text" class="form-control" id="posted_by" name="posted_by"
                           placeholder="Your name" required>
                </div>

                <div class="d-grid gap-2">
                    <button type="submit" class="btn btn-primary">Post Job</button>
                    <a href="/" class="btn btn-outline-secondary">Cancel</a>
                </div>
            </form>

        </div>
    </div>
</div>
{% endblock %}
```

---

### `nginx.conf`

```nginx
server {
    listen 80;
    server_name _;

    location / {
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Simpler than before — nginx just proxies everything to Flask. No static file routing needed (Bootstrap loads from CDN, Flask serves templates directly).

---

## 4. Local Development

```bash
# Set environment variables
export DB_HOST=localhost
export DB_USER=root
export DB_PASS=yourpassword
export DB_NAME=taskboard

# Install dependencies
pip install -r requirements.txt

# Initialise the database (run once)
mysql -u root -p < deploy/schema.sql

# Start the app
python app.py
# Open http://localhost:5000
```

That's it. No build step. No frontend toolchain. Edit a template, refresh the browser.

---

## 5. AWS Deployment Guide

This section walks through every AWS resource in order. The architecture hits every rubric point.

---

### Step 1 — VPC and Networking

**Create VPC**

| Setting       | Value            |
|---------------|------------------|
| Name          | `taskboard-vpc`  |
| IPv4 CIDR     | `10.0.0.0/16`    |

**Create 6 subnets across 2 AZs:**

| Name                     | AZ         | CIDR             | Type    |
|--------------------------|------------|------------------|---------|
| `public-subnet-1`        | AZ-1 (a)   | `10.0.1.0/24`   | Public  |
| `public-subnet-2`        | AZ-2 (b)   | `10.0.2.0/24`   | Public  |
| `private-app-subnet-1`   | AZ-1 (a)   | `10.0.3.0/24`   | Private |
| `private-app-subnet-2`   | AZ-2 (b)   | `10.0.4.0/24`   | Private |
| `private-db-subnet-1`    | AZ-1 (a)   | `10.0.5.0/24`   | Private |
| `private-db-subnet-2`    | AZ-2 (b)   | `10.0.6.0/24`   | Private |

Enable **Auto-assign public IPv4** on the two public subnets only.

**Create Internet Gateway**

- Name: `taskboard-igw`
- Attach to `taskboard-vpc`

**Create NAT Gateway**

- Name: `taskboard-nat`
- Subnet: `public-subnet-1`
- Allocate a new Elastic IP

**Route Tables**

*Public route table* (`taskboard-rt-public`):

| Destination    | Target            |
|---------------|-------------------|
| `10.0.0.0/16` | local             |
| `0.0.0.0/0`   | `taskboard-igw`   |

Associate with: `public-subnet-1`, `public-subnet-2`

*Private route table* (`taskboard-rt-private`):

| Destination    | Target            |
|---------------|-------------------|
| `10.0.0.0/16` | local             |
| `0.0.0.0/0`   | `taskboard-nat`   |

Associate with: all 4 private subnets

---

### Step 2 — Security Groups

Create in this order (they reference each other).

**SG-ALB** (`taskboard-sg-alb`):

| Type    | Port  | Source         |
|---------|-------|----------------|
| Inbound | 80    | `0.0.0.0/0`   |
| Inbound | 443   | `0.0.0.0/0`   |

**SG-App** (`taskboard-sg-app`):

| Type    | Port  | Source          |
|---------|-------|-----------------|
| Inbound | 80    | `SG-ALB`       |
| Inbound | 443   | `0.0.0.0/0` (SSM endpoint access) |

> **Critical:** Port 80 source must be the ALB **security group ID**, not a CIDR. Markers specifically check this.

**SG-DB** (`taskboard-sg-db`):

| Type    | Port  | Source          |
|---------|-------|-----------------|
| Inbound | 3306  | `SG-App`       |

No SSH rules anywhere. No key pairs.

---

### Step 3 — IAM Role for EC2

**Create IAM Role** (`taskboard-ec2-role`):

- Trusted entity: EC2
- Attach managed policies:
  - `AmazonSSMManagedInstanceCore` — replaces SSH
  - `AmazonS3ReadOnlyAccess` — pull deployment archive from S3

---

### Step 4 — S3 Bucket

**Create bucket** (`taskboard-deploy-<your-student-id>`):

- Block all public access: ON
- Default encryption: SSE-S3
- Purpose: stores deployment archive that EC2 pulls on boot

**Upload the app:**

```bash
# Package everything
tar -czf taskboard-deploy.tar.gz app.py requirements.txt nginx.conf templates/ deploy/

# Upload
aws s3 cp taskboard-deploy.tar.gz s3://taskboard-deploy-<your-student-id>/
```

---

### Step 5 — RDS MySQL

**Create DB Subnet Group** (`taskboard-db-subnets`):

- VPC: `taskboard-vpc`
- Subnets: `private-db-subnet-1` + `private-db-subnet-2`

**Create RDS Instance:**

| Setting                  | Value                          |
|--------------------------|--------------------------------|
| Engine                   | MySQL 8.0                      |
| Template                 | Free tier (or Dev/Test)        |
| DB instance ID           | `taskboard-db`                 |
| Master username          | `admin`                        |
| Master password          | (set and save it)              |
| Instance class           | `db.t3.micro`                  |
| Storage                  | 20 GB GP3                      |
| Multi-AZ                 | **Yes**                        |
| VPC                      | `taskboard-vpc`                |
| Subnet group             | `taskboard-db-subnets`         |
| Public access            | **No**                         |
| Security group           | `taskboard-sg-db`              |
| Encryption at rest       | **Enabled**                    |
| Initial database name    | `taskboard`                    |

Note the **RDS Endpoint** after creation.

**Initialise the schema** (via Session Manager on an EC2 instance once it's running):

```bash
mysql -h <RDS_ENDPOINT> -u admin -p taskboard < deploy/schema.sql
```

---

### Step 6 — Launch Template + Auto Scaling Group

### `deploy/userdata.sh`

This runs on every new EC2 instance at boot. It pulls the app from S3, installs dependencies, and starts everything. This is what makes Auto Scaling self-healing — new instances come up ready without manual intervention.

```bash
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
```

**Create Launch Template** (`taskboard-lt`):

| Setting              | Value                                  |
|----------------------|----------------------------------------|
| AMI                  | Ubuntu 24.04 LTS                       |
| Instance type        | `t3.micro`                             |
| IAM instance profile | `taskboard-ec2-role`                   |
| Security group       | `taskboard-sg-app`                     |
| Key pair             | **None**                               |
| User data            | Paste `userdata.sh` contents           |

**Create Auto Scaling Group** (`taskboard-asg`):

| Setting              | Value                                              |
|----------------------|----------------------------------------------------|
| Launch template      | `taskboard-lt`                                     |
| VPC subnets          | `private-app-subnet-1`, `private-app-subnet-2`     |
| Min capacity         | 2                                                  |
| Desired capacity     | 2                                                  |
| Max capacity         | 4                                                  |
| Health check type    | **ELB** (not EC2)                                  |
| Health check grace   | 300 seconds                                        |

Add **Target Tracking Scaling Policy**: average CPU at 60%.

---

### Step 7 — Application Load Balancer

**Create Target Group** (`taskboard-tg`):

| Setting          | Value          |
|------------------|----------------|
| Target type      | Instance       |
| Protocol         | HTTP           |
| Port             | 80             |
| VPC              | `taskboard-vpc`|
| Health check path| `/health`      |

**Create ALB** (`taskboard-alb`):

| Setting        | Value                                       |
|----------------|---------------------------------------------|
| Scheme         | Internet-facing                             |
| Subnets        | `public-subnet-1`, `public-subnet-2`        |
| Security group | `taskboard-sg-alb`                          |
| Listener       | HTTP:80 → forward to `taskboard-tg`         |

Attach `taskboard-tg` to the Auto Scaling Group.

**Your app is live at:** `http://taskboard-alb-xxxx.ap-southeast-2.elb.amazonaws.com`

---

## 6. Mandatory Testing

Screenshot every step. These are required by the rubric.

### Test 1 — High Availability (Instance Failure)

1. **EC2 > Instances** — screenshot showing 2 healthy instances in different AZs
2. **Terminate** one instance
3. **Target Groups > Targets** — screenshot showing one target draining/unhealthy
4. Wait 2–3 minutes
5. **EC2 > Instances** — screenshot showing ASG launched a replacement
6. **Target Groups > Targets** — screenshot showing 2 healthy targets again
7. Open ALB URL in browser — screenshot showing app still works

### Test 2 — Database Failover

1. **RDS > Databases > taskboard-db** — screenshot showing Multi-AZ = Yes, note current AZ
2. **Actions > Reboot** with **"Reboot with failover"** checked
3. Wait ~1 minute
4. **RDS > Databases** — screenshot showing the AZ has changed
5. Open ALB URL, submit a new job — screenshot showing app still works
6. **RDS > Events** — screenshot showing the failover event

---

## 7. Marking Rubric Checklist

Verify every item before submission.

**Architecture Design & Cloud Implementation (12%)**

- [ ] VPC with `10.0.0.0/16` CIDR
- [ ] 6 subnets across 2 AZs (2 public, 2 private app, 2 private DB)
- [ ] Internet Gateway attached to VPC
- [ ] NAT Gateway in public subnet with Elastic IP
- [ ] Public route table → IGW, private route table → NAT
- [ ] ALB in public subnets, internet-facing
- [ ] Auto Scaling Group with min 2 instances in private app subnets
- [ ] RDS Multi-AZ in private DB subnets with DB subnet group
- [ ] All resources correctly configured and connected

**Scalability, HA & Fault Tolerance (10%)**

- [ ] ASG health check type set to ELB (not EC2)
- [ ] Target tracking scaling policy on CPU
- [ ] Instance failure test completed with screenshots
- [ ] DB failover test completed with screenshots
- [ ] App remained accessible throughout both tests

**Security & Best Practices (8%)**

- [ ] SG-ALB: inbound 80/443 from `0.0.0.0/0`
- [ ] SG-App: inbound 80 from SG-ALB (security group reference, not CIDR)
- [ ] SG-DB: inbound 3306 from SG-App (security group reference, not CIDR)
- [ ] No SSH key pair on any instance
- [ ] IAM role with `AmazonSSMManagedInstanceCore` attached to EC2
- [ ] RDS not publicly accessible
- [ ] RDS encryption at rest enabled
- [ ] S3 bucket: public access blocked, default encryption on

**Application Functionality & Documentation (5%)**

- [ ] Home page loads and displays job listings from RDS
- [ ] Post form submits data that persists in RDS
- [ ] Architecture diagram included in submission
- [ ] Design document is clear and concise

**Teamwork & Collaboration (5%)**

- [ ] Equal contribution documented
- [ ] Presentation is clear and professional
