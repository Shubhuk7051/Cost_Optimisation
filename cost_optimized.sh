#!/bin/bash

# ==============================
# Email Configuration
# ==============================
SMTP_SERVER="smtp.office365.com"
SMTP_PORT="587"
SENDER_EMAIL="xxxxx"
export APP_PASSWORD=$APP_PASSWORD
RECIPIENTS=("xxxxxxx")
send_email_via_swaks() {
  local recipients="$1"
  local subject="$2"
  local html_body="$3"
  local attachment="$4"

  local filename
  filename=$(basename "$attachment")
  local boundary="====MULTIPART_BOUNDARY_$(date +%s)===="

  {
    echo "From: $SENDER_EMAIL"
    echo "To: $recipients"
    echo "Subject: $subject"
    echo "MIME-Version: 1.0"
    echo "Content-Type: multipart/mixed; boundary=\"$boundary\""
    echo
    echo "--$boundary"
    echo "Content-Type: text/html; charset=UTF-8"
    echo "Content-Transfer-Encoding: 7bit"
    echo
    echo "$html_body"
    echo
    echo "--$boundary"
    echo "Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet; name=\"$filename\""
    echo "Content-Disposition: attachment; filename=\"$filename\""
    echo "Content-Transfer-Encoding: base64"
    echo
    base64 "$attachment"
    echo
    echo "--$boundary--"
  } | swaks \
    --to "$recipients" \
    --from "$SENDER_EMAIL" \
    --server "$SMTP_SERVER" \
    --port "$SMTP_PORT" \
    --tls \
    --auth LOGIN \
    --auth-user "$SENDER_EMAIL" \
    --auth-password "$APP_PASSWORD" \
    --data -
}

############################################
# AWS Unused Resource + Cost Report Script
############################################
export AWS_ACCESS_KEY_ID="$AWS_ACCESS_KEY_ID"
export AWS_SECRET_ACCESS_KEY="$AWS_SECRET_ACCESS_KEY"


REGION="us-east-2"
DATE=$(date +%F)
OUTPUT_DIR="/home/ubuntu/aws_cost_analysis"
START_DATE=$(date +"%Y-%m-01")
END_DATE=$(date +"%Y-%m-%d")
echo "Cleaning old CSV and Excel files..."

find "$OUTPUT_DIR" -type f \( -name "*.csv" -o -name "*.xlsx" \) -delete

############################################
# 1️⃣ Unassociated Elastic IPs
############################################
echo "Fetching Unassociated EIPs..."

START_DATE=$(date +"%Y-%m-01")
END_DATE=$(date +"%Y-%m-%d")

# Calculate number of days between start and end
DAYS=$(( ( $(date -d "$END_DATE" +%s) - $(date -d "$START_DATE" +%s) ) / 86400 + 1 ))

EIP_FILE="$OUTPUT_DIR/unused_eip.csv"

echo "PublicIP,AllocationId,MTD_Cost(USD)" > "$EIP_FILE"
echo "" >> "$EBS_FILE"
echo "Report Period: $START_DATE to $END_DATE" >> "$EIP_FILE"
echo "" >> "$EIP_FILE"

TOTAL_EIP_COST=0

while read ip alloc; do

  COST=$(awk "BEGIN {printf \"%.4f\", $DAYS * 24 * 0.005}")

  TOTAL_EIP_COST=$(awk "BEGIN {print $TOTAL_EIP_COST + $COST}")

  echo "$ip,$alloc,$COST" >> "$EIP_FILE"

done < <(
  aws ec2 describe-addresses \
    --region "$REGION" \
    --query "Addresses[?AssociationId==null].[PublicIp,AllocationId]" \
    --output text
)

printf ",,Total Idle EIP Cost,%.4f\n" "$TOTAL_EIP_COST" >> "$EIP_FILE"

echo "Total Idle EIP Cost: $(printf "%.4f" "$TOTAL_EIP_COST")"


############################################
# 2️⃣ Unattached EBS Volumes
############################################
echo "Fetching Unattached EBS Volumes..."

START_DATE=$(date +"%Y-%m-01")
END_DATE=$(date +"%Y-%m-%d")

EBS_FILE="$OUTPUT_DIR/unattached_ebs.csv"
TOTAL_EBS_COST=0

echo "VolumeId,Size(GB),AZ,vol-name,MTD_Cost(USD)" > "$EBS_FILE"
echo "" >> "$EBS_FILE"
echo "Report Period: $START_DATE to $END_DATE" >> "$EBS_FILE"
echo "" >> "$EBS_FILE"

while read vol_id size az; do

    VOL_NAME=$(aws ec2 describe-tags \
      --region "$REGION" \
      --filters Name=resource-id,Values="$vol_id" Name=key,Values=vol-name \
      --query "Tags[0].Value" \
      --output text 2>/dev/null)

    [ "$VOL_NAME" = "None" ] && VOL_NAME="NA"

    COST=$(aws ce get-cost-and-usage-with-resources \
      --time-period Start="$START_DATE",End="$END_DATE" \
      --granularity MONTHLY \
      --metrics UnblendedCost \
      --filter "{
        \"Dimensions\": {
          \"Key\": \"RESOURCE_ID\",
          \"Values\": [\"$vol_id\"]
        }
      }" \
      --group-by Type=DIMENSION,Key=RESOURCE_ID \
      --query "ResultsByTime[].Groups[].Metrics.UnblendedCost.Amount" \
      --output text 2>/dev/null)

    COST=${COST:-0.00}

    TOTAL_EBS_COST=$(awk "BEGIN {print $TOTAL_EBS_COST + $COST}")

    echo "$vol_id,$size,$az,$VOL_NAME,$COST" >> "$EBS_FILE"

done < <(
    aws ec2 describe-volumes \
      --region "$REGION" \
      --filters Name=status,Values=available \
      --query "Volumes[*].[VolumeId,Size,AvailabilityZone]" \
      --output text
)

printf ",,,Total Unattached EBS Cost,%.2f\n" "$TOTAL_EBS_COST" >> "$EBS_FILE"

echo "Total Unattached EBS Cost: $(printf "%.2f" "$TOTAL_EBS_COST")"

############################################
# 3️⃣ Stopped EC2 Instances
############################################
echo "Fetching Stopped EC2 Instances..."

START_DATE=$(date +"%Y-%m-01")
END_DATE=$(date +"%Y-%m-%d")

STD_INSTANCE_FILE="$OUTPUT_DIR/stopped_ec2.csv"
echo "Report Period: $START_DATE to $END_DATE" > "$STD_INSTANCE_FILE"
echo "" >> "$STD_INSTANCE_FILE"

# GET EBS SIZE + COST
get_ebs_size_and_cost() {
  local instance_id="$1"

  TOTAL_SIZE=0
  TOTAL_EBS_COST=0.00

  VOLUMES=$(aws ec2 describe-volumes \
    --region "$REGION" \
    --filters Name=attachment.instance-id,Values="$instance_id" \
    --query "Volumes[*].[VolumeId,Size]" \
    --output text)

  if [ -z "$VOLUMES" ]; then
    echo "0|0.00"
    return
  fi

  while read -r vol_id size; do
    TOTAL_SIZE=$((TOTAL_SIZE + size))

    VOL_COST=$(aws ce get-cost-and-usage-with-resources \
      --time-period Start="$START_DATE",End="$END_DATE" \
      --granularity MONTHLY \
      --metrics UnblendedCost \
      --filter "{
        \"Dimensions\": {
          \"Key\": \"RESOURCE_ID\",
          \"Values\": [\"$vol_id\"]
        }
      }" \
      --group-by Type=DIMENSION,Key=RESOURCE_ID \
      --query "ResultsByTime[].Groups[].Metrics.UnblendedCost.Amount" \
      --output text 2>/dev/null | \
      awk '{sum+=$1} END {printf "%.2f", sum+0}')

    TOTAL_EBS_COST=$(awk "BEGIN {printf \"%.2f\", $TOTAL_EBS_COST + ${VOL_COST:-0}}")

  done <<< "$VOLUMES"

  printf "%s|%.2f" "$TOTAL_SIZE" "$TOTAL_EBS_COST"
}

STOPPED_INSTANCES=$(aws ec2 describe-instances \
  --region "$REGION" \
  --filters Name=instance-state-name,Values=stopped \
  --query "Reservations[*].Instances[*].[InstanceId,InstanceType,State.Name,Tags[?Key=='Name'].Value|[0],Tags[?Key=='Project'].Value|[0],Tags[?Key=='Environment'].Value|[0],StateTransitionReason]" \
  --output text | sed 's/\t/|/g')

SORTED_STOPPED=$(echo "$STOPPED_INSTANCES" | while IFS="|" read -r id type state name project env reason; do
  [[ "$reason" =~ \((.*)\) ]] && stopped_date="${BASH_REMATCH[1]}" || stopped_date="-"
  read ebs_size ebs_cost <<< "$(get_ebs_size_and_cost "$id" "$name" | tr '|' ' ')"
  echo "$id|$type|$state|$name|${project:-Unknown}|${env:-Unknown}|$stopped_date|$ebs_size|$ebs_cost"
done | sort -t"|" -k5)

{
echo "InstanceId,Type,State,Name,Project,Environment,Stopped Date,EBS_Size_GB,MTD_Cost(USD)"
echo "$SORTED_STOPPED" | sed 's/|/,/g'
} >> "$STD_INSTANCE_FILE"


# ---- ADD TOTAL COST ----
TOTAL_STOPPED_COST=$(echo "$SORTED_STOPPED" | awk -F"|" '{sum+=$9} END {printf "%.2f", sum}')

echo ",,,,,,,Total Stopped EC2 Cost,$TOTAL_STOPPED_COST" >> "$STD_INSTANCE_FILE"

echo "Total Stopped EC2 Cost: $TOTAL_STOPPED_COST"


############################################
# 4️⃣ Load Balancers
############################################
echo "Fetching Idle Load Balancers with MTD Cost..."

LB_FILE="$OUTPUT_DIR/idle_loadbalancers.csv"
echo "LoadBalancerName,Type,State,TargetGroups,Reason,Region,MTD_Cost_USD" > "$LB_FILE"
echo "" >> "$LB_FILE"
echo "Report Period: $START_DATE to $END_DATE" >> "$LB_FILE"
echo "" >> "$LB_FILE"

TOTAL_IDLE_COST=0

# Date range: First day to yesterday
START_DATE=$(date +"%Y-%m-01")
END_DATE=$(date +"%Y-%m-%d")

LOAD_BALANCERS=$(aws elbv2 describe-load-balancers \
  --region "$REGION" \
  --query "LoadBalancers[*].[LoadBalancerArn,LoadBalancerName,Type,State.Code]" \
  --output text)

while IFS=$'\t' read -r LB_ARN LB_NAME LB_TYPE LB_STATE; do

    TG_DATA=$(aws elbv2 describe-target-groups \
        --region "$REGION" \
        --query "TargetGroups[?LoadBalancerArns[?contains(@, \`$LB_ARN\`)]].[TargetGroupArn,TargetGroupName]" \
        --output text)

    REASON=""
    TG_NAMES=""
    TOTAL_TARGETS=0

    if [ -z "$TG_DATA" ]; then
        REASON="No Target Groups"
        TG_NAMES="NA"
    else
        while IFS=$'\t' read -r TG_ARN TG_NAME; do
            TG_NAMES+="$TG_NAME;"
            TARGET_COUNT=$(aws elbv2 describe-target-health \
                --region "$REGION" \
                --target-group-arn "$TG_ARN" \
                --query "TargetHealthDescriptions[*].Target.Id" \
                --output text | wc -w)
            TOTAL_TARGETS=$((TOTAL_TARGETS + TARGET_COUNT))
        done <<< "$TG_DATA"

        TG_NAMES=$(echo "$TG_NAMES" | sed 's/;$//')

        if [ "$TOTAL_TARGETS" -eq 0 ]; then
            REASON="No Registered Targets"
        fi
    fi

    if [ -n "$REASON" ]; then

        LB_COST=$(aws ce get-cost-and-usage \
            --time-period Start=$START_DATE,End=$END_DATE \
            --granularity MONTHLY \
            --metrics "UnblendedCost" \
            --filter "{
                \"Tags\": {
                    \"Key\": \"Name\",
                    \"Values\": [\"$LB_NAME\"]
                }
            }" \
            --query "ResultsByTime[0].Total.UnblendedCost.Amount" \
            --output text 2>/dev/null)

        LB_COST=${LB_COST:-0}
        LB_COST=$(printf "%.2f" "$LB_COST")

        # Proper floating addition
        TOTAL_IDLE_COST=$(awk "BEGIN {print $TOTAL_IDLE_COST + $LB_COST}")

        echo "$LB_NAME,$LB_TYPE,$LB_STATE,\"$TG_NAMES\",$REASON,$REGION,$LB_COST" >> "$LB_FILE"
    fi

done <<< "$LOAD_BALANCERS"

TOTAL_IDLE_COST=$(printf "%.2f" "$TOTAL_IDLE_COST")

echo ",,,,,Total Idle LB Cost,$TOTAL_IDLE_COST" >> "$LB_FILE"

echo "Total Idle LB Cost: $TOTAL_IDLE_COST"


############################################
# 5️⃣ Snapshots Before 2025
############################################
echo "Fetching Snapshots Created Before 2025..."

SNAP_START_DATE=$(date +"%Y-%m-01")
SNAP_END_DATE=$(date +"%Y-%m-%d")

SNAP_FILE="$OUTPUT_DIR/old_snapshots.csv"

echo "This report contains snapshots created before the year 2025." > "$SNAP_FILE"
echo "" >> "$SNAP_FILE"
echo "SnapshotId,FullSnapshotSize(GB),VolumeSize(GB),StorageTier,State,StartTime,MTD_Cost(USD)" >> "$SNAP_FILE"
echo "" >> "$SNAP_FILE"
echo "Report Period: $SNAP_START_DATE to $SNAP_END_DATE" >> "$SNAP_FILE"
echo "" >> "$SNAP_FILE"
TOTAL_SNAP_COST=0

# Get snapshots created before 2025-01-01
SNAPSHOTS=$(aws ec2 describe-snapshots \
  --region "$REGION" \
  --owner-ids self \
  --query "Snapshots[?StartTime<='2024-12-31'].\
[SnapshotId,FullSnapshotSizeInBytes,VolumeSize,StorageTier,State,StartTime]" \
  --output text)

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

while read snap_id full_size_bytes vol_size tier state start_time; do

    # Convert FullSnapshotSize from bytes → GB
    FULL_SIZE_GB=$(awk "BEGIN {printf \"%.2f\", $full_size_bytes/1024/1024/1024}")
    
   
	SNAP_ARN="arn:aws:ec2:$REGION:$ACCOUNT_ID:snapshot/$snap_id"
    echo $SNAP_ARN

    SNAP_COST=$(aws ce get-cost-and-usage-with-resources \
      --time-period Start="$SNAP_START_DATE",End="$SNAP_END_DATE" \
      --granularity MONTHLY \
      --metrics UnblendedCost \
      --filter "{
        \"Dimensions\": {
          \"Key\": \"RESOURCE_ID\",
          \"Values\": [\"$SNAP_ARN\"]
        }
      }" \
      --group-by Type=DIMENSION,Key=RESOURCE_ID \
      --query "ResultsByTime[].Groups[].Metrics.UnblendedCost.Amount" \
      --output text 2>/dev/null | \
      awk '{sum+=$1} END {printf "%.2f", sum+0}')

    SNAP_COST=${SNAP_COST:-0.00}

    TOTAL_SNAP_COST=$(awk "BEGIN {print $TOTAL_SNAP_COST + $SNAP_COST}")

    echo "$snap_id,$FULL_SIZE_GB,$vol_size,$tier,$state,$start_time,$SNAP_COST" >> "$SNAP_FILE"

done <<< "$SNAPSHOTS"

TOTAL_SNAP_COST=$(printf "%.2f" "$TOTAL_SNAP_COST")

echo ",,,,,Total Snapshot Cost,$TOTAL_SNAP_COST" >> "$SNAP_FILE"

echo "Total Snapshot Cost: $TOTAL_SNAP_COST"

############################################
# Total Cost
############################################

TOTAL_COST=$(awk "BEGIN {print $TOTAL_IDLE_COST + $TOTAL_EBS_COST + $TOTAL_STOPPED_COST + $TOTAL_EIP_COST + $TOTAL_SNAP_COST}")

############################################
# 7️⃣ Generate Multi-Sheet Excel
############################################
echo "Generating Excel Report..."

EXCEL_FILE="$OUTPUT_DIR/aws_cost_report.xlsx"

############################################
# Mail Body
############################################
EMAIL_BODY="<html>
<body style='font-family: Arial, sans-serif;'>
<h3>📊 Unused AWS Resources Report</h3>

<p>Hello Team,</p>

<p>The Unused AWS Resources report has been generated successfully.</p>

<p><b>Report Period:</b> $START_DATE to $END_DATE (End Date Excluded)</p>

<p><b>Services Analyzed for Cost Optimization:</b></p>
<ul>
  <li>Amazon ELB – Idle Load Balancers</li>
  <li>Amazon EBS – Unattached Volumes</li>
  <li>Amazon EC2 – Stopped Instances</li>
  <li>Amazon EBS – Snapshots created before 2025</li>
  <li>Elastic IP Addresses – Not associated with any instance/resource</li>
</ul>

<p>Please find the attached Excel report. Each AWS service has been organized into separate tabs for easier review and analysis.</p>

<p style='color:#d9534f; font-size:16px;'>
<b>Total Approximate Cost Savings Opportunity (MTD): $TOTAL_COST USD</b>
</p>

<p>This represents the estimated Month-To-Date cost that can potentially be saved by removing or optimizing the identified idle resources.</p>

<hr>

<p><b>Generated On:</b> $(date)</p>

<p>Regards,<br>
<b>Ascendeum DevOps</b></p>

</body>
</html>"

ssconvert --merge-to="$EXCEL_FILE" "$OUTPUT_DIR"/*.csv

echo "---------------------------------------"
echo "Report Generated Successfully!"
echo "Location: $EXCEL_FILE"
echo "---------------------------------------"

# ==============================
# Send Email with Excel Attachment
# ==============================
TO_EMAILS=$(IFS=,; echo "${RECIPIENTS[*]}")

send_email_via_swaks \
"$TO_EMAILS" \
"AWS Unused Resource Analysis – $TOTAL_COST USD Monthly Savings Opportunity" \
"$EMAIL_BODY" \
"$EXCEL_FILE"

