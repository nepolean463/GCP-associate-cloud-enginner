# Create and Configure VPC Networks (CBL057) — End-to-End CLI Guide (MOP)

This document provides the complete end-to-end `gcloud` CLI Method of Procedure (MOP) for **CBL057: Create and Configure VPC Networks**—covering exploring and deleting the `default` VPC, creating an auto-mode VPC (`mynetwork`) with IAP and standard firewall rules, converting `mynetwork` to custom mode, building `managementnet` and `privatenet` custom-mode VPCs, provisioning VMs across all three networks, and verifying intra-VPC vs. cross-VPC connectivity.

---

## Prerequisites & Environment Setup

Set your lab project ID and assigned regions/zones before executing the steps below (replace placeholders with your assigned lab values):

```bash
export PROJECT_ID="qwiklabs-gcp-03-aa696d470ccd"
export REGION_1="us-east4"
export ZONE_1="us-east4-c"
export REGION_2="asia-southeast1"
export ZONE_2="asia-southeast1-b"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

---

## Task 1: Explore and Delete the `default` VPC Network

### 1.1 View subnets, routes, and firewall rules on `default`

```bash
# View VPC networks
gcloud compute networks list

# View subnets on the default network
gcloud compute networks subnets list --network=default

# View routes on the default network filtered by Region 1
gcloud compute routes list --filter="network:default"

# View firewall rules on the default network
gcloud compute firewall-rules list --filter="network=default"
```

### 1.2 Delete all firewall rules on `default`

Delete all `default` network firewall rules (using `--format="value(name)"` avoids hardcoding rule names):

```bash
gcloud compute firewall-rules delete \
  $(gcloud compute firewall-rules list --filter="network=default" --format="value(name)") \
  --quiet
```

*(Or delete the 4 standard rules explicitly if only those exist:)*

```bash
gcloud compute firewall-rules delete \
  default-allow-icmp \
  default-allow-rdp \
  default-allow-ssh \
  default-allow-internal \
  --quiet
```

### 1.3 Delete the `default` VPC network

```bash
gcloud compute networks delete default --quiet
```

### 1.4 Verify no networks, routes, or firewall rules remain

```bash
gcloud compute networks list
gcloud compute routes list
gcloud compute firewall-rules list
```

Expected output for all three commands: `Listed 0 items.`

> **Check Question:** *Without a VPC network, you cannot create VM instances, containers, or App Engine applications.*
> **Answer:** **True**

### 1.5 Verify VM creation fails without a VPC network

```bash
gcloud compute instances create test-no-vpc --zone="$ZONE_1"
```

**Expected result:** Fails because the `default` network does not exist and no VPC network/subnet is available.

---

## Task 2: Create an Auto-Mode Network (`mynetwork`), VMs, and Convert to Custom Mode

### 2.1 Enable required APIs

```bash
gcloud services enable \
  iap.googleapis.com \
  networkmanagement.googleapis.com
```

### 2.2 Create the auto-mode VPC network (`mynetwork`)

```bash
gcloud compute networks create mynetwork --subnet-mode=auto
```

### 2.3 Create the 4 standard firewall rules on `mynetwork`

Unlike the Cloud Console, `gcloud compute networks create` does not create firewall rules automatically. Create all 4 rules at priority `65534` (evaluated before the implied `65535` `deny-all-ingress` and `allow-all-egress` rules):

```bash
# Allow all internal traffic across auto-mode subnets (10.128.0.0/9)
gcloud compute firewall-rules create mynetwork-allow-custom \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=all \
  --source-ranges=10.128.0.0/9

# Allow ICMP (ping) from anywhere
gcloud compute firewall-rules create mynetwork-allow-icmp \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=icmp \
  --source-ranges=0.0.0.0/0

# Allow RDP (TCP 3389) from anywhere
gcloud compute firewall-rules create mynetwork-allow-rdp \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=tcp:3389 \
  --source-ranges=0.0.0.0/0

# Allow SSH (TCP 22) from anywhere
gcloud compute firewall-rules create mynetwork-allow-ssh \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=tcp:22 \
  --source-ranges=0.0.0.0/0
```

> **Note on `10.128.0.0/9`:** Cloud Console auto-populates `10.128.0.0/9` behind the scenes when creating `mynetwork-allow-custom`. GCP reserves `10.128.0.0/9` (`10.128.0.0` – `10.255.255.255`) for all auto-mode `/20` regional subnets, so a single rule allows internal VM-to-VM traffic across every region while excluding external IPs.

### 2.4 Inspect auto-created subnet IP ranges in `REGION_1` and `REGION_2`

```bash
# List all auto-created subnets in mynetwork (helpful in Qwiklabs when org policies restrict allowed regions)
gcloud compute networks subnets list \
  --network=mynetwork \
  --format="table(name,region,ipCidrRange)"

# Or filter specifically for Region 1 and Region 2
gcloud compute networks subnets list \
  --network=mynetwork \
  --filter="region:($REGION_1 $REGION_2)" \
  --format="table(name,region,ipCidrRange)"
```

### 2.5 Add the IAP SSH firewall rule (`allow-iap-ssh`)

Allow SSH (`tcp:22`) from Cloud IAP's IP range (`35.235.240.0/20`) to instances tagged `iap-gce`:

```bash
gcloud compute firewall-rules create allow-iap-ssh \
  --network=mynetwork \
  --priority=1000 \
  --direction=INGRESS \
  --action=ALLOW \
  --rules=tcp:22 \
  --source-ranges=35.235.240.0/20 \
  --target-tags=iap-gce
```

### 2.6 Create `mynet-us-vm` (Region 1) and `mynet-notus-vm` (Region 2)

```bash
# Region 1 / Zone 1
gcloud compute instances create mynet-us-vm \
  --zone="$ZONE_1" \
  --machine-type=e2-medium \
  --network=mynetwork \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --tags=iap-gce

# Region 2 / Zone 2
gcloud compute instances create mynet-notus-vm \
  --zone="$ZONE_2" \
  --machine-type=e2-medium \
  --network=mynetwork \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --tags=iap-gce
```

### 2.7 Record `mynet-notus-vm` IPs & verify connectivity

```bash
gcloud compute instances list

export MYNET_NOTUS_INTERNAL_IP=$(gcloud compute instances describe mynet-notus-vm \
  --zone="$ZONE_2" \
  --format="value(networkInterfaces[0].networkIP)")

export MYNET_NOTUS_EXTERNAL_IP=$(gcloud compute instances describe mynet-notus-vm \
  --zone="$ZONE_2" \
  --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

echo "mynet-notus-vm Internal IP: $MYNET_NOTUS_INTERNAL_IP"
echo "mynet-notus-vm External IP: $MYNET_NOTUS_EXTERNAL_IP"
```

SSH into `mynet-us-vm` using IAP tunneling:

```bash
gcloud compute ssh mynet-us-vm \
  --zone="$ZONE_1" \
  --tunnel-through-iap
```

Inside the `mynet-us-vm` SSH session, test internal and external ICMP connectivity to `mynet-notus-vm`, then exit:

```bash
# Internal IP (allowed by mynetwork-allow-custom)
ping -c 3 <MYNET_NOTUS_INTERNAL_IP>

# External IP (allowed by mynetwork-allow-icmp)
ping -c 3 <MYNET_NOTUS_EXTERNAL_IP>

exit
```

> **Check Question:** *Which firewall rule allows the ping to `mynet-notus-vm`'s external IP address?*
> **Answer:** **`mynetwork-allow-icmp`**

### 2.8 Convert `mynetwork` from Auto mode to Custom mode

Run this from Cloud Shell / your local terminal (not inside the `mynet-us-vm` SSH session) to convert `mynetwork` to custom mode so new subnets are not automatically created when GCP adds new regions (note: this action cannot be undone, and any future VMs on `mynetwork` must specify `--subnet=mynetwork` instead of only `--network=mynetwork`):

```bash
gcloud compute networks update mynetwork --switch-to-custom-subnet-mode
```

Verify the `SUBNET_MODE` changed from `AUTO` to `CUSTOM`:

```bash
gcloud compute networks list --filter="name=mynetwork"
```

---

## Task 3: Create Custom-Mode Networks, Firewall Rules, and VMs

Create two custom-mode networks (`managementnet` and `privatenet`) with non-overlapping CIDR ranges:

| VPC Network | Subnet Name | Region | IPv4 CIDR Range | VM Instance (`e2-micro`, `$ZONE_1`) |
| :--- | :--- | :--- | :--- | :--- |
| `managementnet` | `managementsubnet-us` | `$REGION_1` | `10.240.0.0/20` | `managementnet-us-vm` |
| `privatenet` | `privatesubnet-us` | `$REGION_1` | `172.16.0.0/24` | `privatenet-us-vm` |
| `privatenet` | `privatesubnet-notus` | `$REGION_2` | `172.20.0.0/20` | *(no VM in this lab)* |

### 3.1 Create `managementnet` and `managementsubnet-us`

```bash
gcloud compute networks create managementnet --subnet-mode=custom

gcloud compute networks subnets create managementsubnet-us \
  --network=managementnet \
  --region="$REGION_1" \
  --range=10.240.0.0/20
```

### 3.2 Create `privatenet`, `privatesubnet-us`, and `privatesubnet-notus`

```bash
gcloud compute networks create privatenet --subnet-mode=custom

gcloud compute networks subnets create privatesubnet-us \
  --network=privatenet \
  --region="$REGION_1" \
  --range=172.16.0.0/24

gcloud compute networks subnets create privatesubnet-notus \
  --network=privatenet \
  --region="$REGION_2" \
  --range=172.20.0.0/20
```

Verify all VPC networks and subnets:

```bash
gcloud compute networks list
gcloud compute networks subnets list --sort-by=NETWORK
```

### 3.3 Create firewall rules for `managementnet` and `privatenet`

```bash
# Firewall rule for managementnet
gcloud compute firewall-rules create managementnet-allow-icmp-ssh-rdp \
  --direction=INGRESS \
  --priority=1000 \
  --network=managementnet \
  --action=ALLOW \
  --rules=icmp,tcp:22,tcp:3389 \
  --source-ranges=0.0.0.0/0

# Firewall rule for privatenet
gcloud compute firewall-rules create privatenet-allow-icmp-ssh-rdp \
  --direction=INGRESS \
  --priority=1000 \
  --network=privatenet \
  --action=ALLOW \
  --rules=icmp,tcp:22,tcp:3389 \
  --source-ranges=0.0.0.0/0
```

Verify all firewall rules sorted by network:

```bash
gcloud compute firewall-rules list --sort-by=NETWORK
```

### 3.4 Create `managementnet-us-vm` and `privatenet-us-vm`

```bash
# VM in managementnet (managementsubnet-us)
gcloud compute instances create managementnet-us-vm \
  --zone="$ZONE_1" \
  --machine-type=e2-micro \
  --subnet=managementsubnet-us \
  --image-family=debian-12 \
  --image-project=debian-cloud

# VM in privatenet (privatesubnet-us)
gcloud compute instances create privatenet-us-vm \
  --zone="$ZONE_1" \
  --machine-type=e2-micro \
  --subnet=privatesubnet-us \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --boot-disk-size=10GB \
  --boot-disk-type=pd-standard \
  --boot-disk-device-name=privatenet-us-vm
```

Verify all 4 VM instances sorted by zone:

```bash
gcloud compute instances list --sort-by=ZONE
```

---

## Task 4: Explore Connectivity Across VPC Networks

### 4.1 Collect internal and external IP addresses of the target VMs

```bash
export MGMT_INTERNAL_IP=$(gcloud compute instances describe managementnet-us-vm \
  --zone="$ZONE_1" --format="value(networkInterfaces[0].networkIP)")
export MGMT_EXTERNAL_IP=$(gcloud compute instances describe managementnet-us-vm \
  --zone="$ZONE_1" --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

export PRIV_INTERNAL_IP=$(gcloud compute instances describe privatenet-us-vm \
  --zone="$ZONE_1" --format="value(networkInterfaces[0].networkIP)")
export PRIV_EXTERNAL_IP=$(gcloud compute instances describe privatenet-us-vm \
  --zone="$ZONE_1" --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

echo "mynet-notus-vm     -> Internal: $MYNET_NOTUS_INTERNAL_IP | External: $MYNET_NOTUS_EXTERNAL_IP"
echo "managementnet-us-vm -> Internal: $MGMT_INTERNAL_IP | External: $MGMT_EXTERNAL_IP"
echo "privatenet-us-vm    -> Internal: $PRIV_INTERNAL_IP | External: $PRIV_EXTERNAL_IP"
```

### 4.2 Ping external IP addresses from `mynet-us-vm`

Connect to `mynet-us-vm` via IAP:

```bash
gcloud compute ssh mynet-us-vm \
  --zone="$ZONE_1" \
  --tunnel-through-iap
```

Inside `mynet-us-vm`, ping all three external IPs:

```bash
ping -c 3 <MYNET_NOTUS_EXTERNAL_IP>
ping -c 3 <MGMT_EXTERNAL_IP>
ping -c 3 <PRIV_EXTERNAL_IP>
```

**Expected result:** All 3 external IP pings **succeed** (`0% packet loss`) because public ICMP ingress is permitted by each network's ICMP firewall rule (`mynetwork-allow-icmp`, `managementnet-allow-icmp-ssh-rdp`, and `privatenet-allow-icmp-ssh-rdp`).

### 4.3 Ping internal IP addresses from `mynet-us-vm`

> **Check Question:** *Which instances should you be able to ping from `mynet-us-vm` using internal IP addresses?*
> **Answer:** **`mynet-notus-vm`** only (`managementnet-us-vm` and `privatenet-us-vm` are in separate, isolated VPC networks).

Inside `mynet-us-vm`, ping all three internal IPs:

```bash
# Succeeds (same VPC network: mynetwork)
ping -c 3 <MYNET_NOTUS_INTERNAL_IP>

# Fails with 100% packet loss (different VPC: managementnet)
ping -c 3 <MGMT_INTERNAL_IP>

# Fails with 100% packet loss (different VPC: privatenet)
ping -c 3 <PRIV_INTERNAL_IP>

exit
```

*(Optional non-interactive check from your local shell/Cloud Shell:)*

```bash
gcloud compute ssh mynet-us-vm --zone="$ZONE_1" --tunnel-through-iap \
  --command="ping -c 3 $MYNET_NOTUS_INTERNAL_IP; ping -c 3 $MGMT_INTERNAL_IP; ping -c 3 $PRIV_INTERNAL_IP"
```

---

## Task 5: Review Summary

| Test from `mynet-us-vm` (`mynetwork`, `$ZONE_1`) | Target VPC | Target Zone | External IP Ping | Internal IP Ping | Reason |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`mynet-notus-vm`** | `mynetwork` | `$ZONE_2` | Succeeds | **Succeeds** | Same VPC (`mynetwork`) + `mynetwork-allow-custom` & `mynetwork-allow-icmp` |
| **`managementnet-us-vm`** | `managementnet` | `$ZONE_1` | Succeeds | **Fails (100% loss)** | Isolated VPC network (no VPC peering or VPN configured) |
| **`privatenet-us-vm`** | `privatenet` | `$ZONE_1` | Succeeds | **Fails (100% loss)** | Isolated VPC network (no VPC peering or VPN configured) |

Key takeaways:
- VPC networks are **global**, isolated private networking domains; VMs in different VPCs cannot communicate over internal IPs—even in the **same zone**—without VPC Network Peering, Cloud VPN, or Cloud Interconnect.
- VMs in the **same VPC** can communicate over internal IPs across different regions and continents.
- Converting an auto-mode VPC to **custom mode** prevents unexpected future subnet CIDR allocations and is recommended for production workloads.

---

## Optional Cleanup

If you want to tear down the resources manually outside a temporary lab:

```bash
# Delete VM instances
gcloud compute instances delete mynet-us-vm managementnet-us-vm privatenet-us-vm --zone="$ZONE_1" --quiet
gcloud compute instances delete mynet-notus-vm --zone="$ZONE_2" --quiet

# Delete firewall rules
gcloud compute firewall-rules delete \
  mynetwork-allow-custom mynetwork-allow-icmp mynetwork-allow-rdp mynetwork-allow-ssh allow-iap-ssh \
  managementnet-allow-icmp-ssh-rdp privatenet-allow-icmp-ssh-rdp \
  --quiet

# Delete custom subnets (required before deleting custom-mode VPCs)
gcloud compute networks subnets delete managementsubnet-us --region="$REGION_1" --quiet
gcloud compute networks subnets delete privatesubnet-us --region="$REGION_1" --quiet
gcloud compute networks subnets delete privatesubnet-notus --region="$REGION_2" --quiet
# Note: mynetwork (now custom mode) still has auto-created subnets in all regions that must be deleted before deleting mynetwork:
for row in $(gcloud compute networks subnets list --network=mynetwork --format="csv[no-heading](name,region.basename())"); do
  SUBNET_NAME="${row%%,*}"
  SUBNET_REGION="${row##*,}"
  gcloud compute networks subnets delete "$SUBNET_NAME" --region="$SUBNET_REGION" --quiet
done

# Delete VPC networks
gcloud compute networks delete mynetwork managementnet privatenet --quiet
```
