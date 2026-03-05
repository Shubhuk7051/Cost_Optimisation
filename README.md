# AWS Cost Optimization Automation Tool

## 📌 Overview

AWS Cost Optimization Automation Tool is a Bash-based solution designed to identify unused AWS resources and calculate resource-level Month-To-Date (MTD) cost using AWS Cost Explorer APIs.

The tool generates a multi-sheet Excel report and sends automated email notifications highlighting potential cost-saving opportunities. It helps teams proactively manage cloud expenses and improve FinOps visibility.

---

## 🚀 Key Features

- Identifies unused AWS resources:
  - Unassociated Elastic IPs
  - Unattached EBS Volumes
  - Stopped EC2 Instances (including attached EBS cost)
  - Idle Load Balancers (no target groups / no registered targets)
  - EBS Snapshots created before a defined threshold

- Performs resource-level cost calculation using:
  - AWS Cost Explorer API
  - `RESOURCE_ID` dimension filtering
  - UnblendedCost metric

- Generates multi-sheet Excel report (CSV → Excel conversion)
- Sends automated HTML email notifications with attachment
- Calculates total Month-To-Date savings opportunity

---

## 🛠 Technologies Used

- Bash Scripting
- AWS CLI
- AWS Cost Explorer API
- EC2 / EBS / ELB APIs
- swaks (SMTP email client)
- ssconvert (Excel generation tool)

---

## 📊 Cost Calculation Methodology

The script uses the AWS Cost Explorer API:

- `get-cost-and-usage-with-resources`
- `RESOURCE_ID` dimension filtering
- Monthly granularity
- UnblendedCost metric

This ensures accurate, resource-level cost visibility rather than static price estimation.

---

## 📂 Report Output

The generated Excel report contains separate sheets for:

- Idle Load Balancers
- Unattached EBS Volumes
- Stopped EC2 Instances
- Unassociated Elastic IPs
- Old Snapshots

The report includes:

- Resource ID
- Metadata (tags, region, state, etc.)
- Month-To-Date Cost (USD)
- Total cost summary per service
- Overall potential savings amount

---

## 📅 Scheduling

The script is designed to run periodically via:

- Cron jobs (e.g., every 7 days)
- CI/CD scheduled workflows (optional enhancement)

---

## 📧 Email Notification

- HTML-formatted email body
- Excel attachment included
- SMTP authentication supported (Office365 compatible)

---

## 🔐 Security Best Practices

- AWS credentials should be provided via:
  - IAM role (recommended)
  - Environment variables
- SMTP credentials should not be hardcoded
- No sensitive information is stored in this repository

## 🎯 Purpose

This automation reduces manual cloud cost audits and improves visibility into unused infrastructure resources, enabling proactive cloud cost governance.

---

## 📜 License

This project is intended for educational and operational automation purposes.