# GCP VPC Networking & Firewall Rules — End-to-End CLI Guide

This document provides the complete end-to-end `gcloud` CLI walkthrough for replicating, testing, and verifying Google Cloud VPC networks, auto-mode subnets, firewall rules, and VM connectivity.

---

## Prerequisites & Environment Setup

Set your target project and lab regions/zones before running the commands (replace the placeholders with your assigned lab values):

```bash
export PROJECT_ID="YOUR_PROJECT_ID"
export REGION_1="us-west1"
export ZONE_1="us-west1-a"
export REGION_2="europe-west4"
export ZONE_2="europe-west4-b"

gcloud config set project "$PROJECT_ID"
```

---

## Task 1: Delete Default Firewall Rules & Default VPC Network

### 1.1 Delete the 6 pre-provisioned firewall rules on `default`

```bash
gcloud compute firewall-rules delete \
  default-allow-icmp \
  default-allow-rdp \
  default-allow-ssh \
  default-allow-internal \
  allow-http-https-dns-egress \
  deny-all-egress \
  --quiet
```

*(Tip: To list only firewall rule names or delete all rules on `default` dynamically without typing each name:)*

```bash
# Print only firewall rule names (using gcloud formatting or awk)
gcloud compute firewall-rules list --format="value(name)"
gcloud compute firewall-rules list | awk 'NR > 1 {print $1}'

# Delete all firewall rules in the default network
gcloud compute firewall-rules delete \
  $(gcloud compute firewall-rules list --filter="network=default" --format="value(name)") \
  --quiet
```

### 1.2 Delete the `default` VPC network

```bash
gcloud compute networks delete default --quiet
```

### 1.3 Verify no networks, routes, or firewall rules remain

```bash
gcloud compute networks list
gcloud compute routes list
gcloud compute firewall-rules list
```

Expected output for all three commands: `Listed 0 items.`

> **Note:** Attempting to create a VM instance right now without a VPC network will fail because every Compute Engine VM requires a VPC network and subnet.

---

## Task 2: Create an Auto-Mode VPC Network, Firewall Rules, and VM Instances

### 2.1 Create the auto-mode VPC network (`mynetwork`)

```bash
gcloud compute networks create mynetwork --subnet-mode=auto
```

### 2.2 Create the 4 standard ingress firewall rules

Unlike the Cloud Console, `gcloud compute networks create` does not create firewall rules automatically. Create all 4 rules on `mynetwork` at priority `65534` (so they are evaluated before the implied `65535` `deny-all-ingress` and `allow-all-egress` rules):

```bash
# Allow all internal traffic across auto-mode subnets (10.128.0.0/9)
gcloud compute firewall-rules create mynetwork-allow-custom \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=all \
  --source-ranges=10.128.0.0/9

# Allow ICMP (ping) from any source
gcloud compute firewall-rules create mynetwork-allow-icmp \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=icmp \
  --source-ranges=0.0.0.0/0

# Allow RDP (TCP 3389) from any source
gcloud compute firewall-rules create mynetwork-allow-rdp \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=tcp:3389 \
  --source-ranges=0.0.0.0/0

# Allow SSH (TCP 22) from any source
gcloud compute firewall-rules create mynetwork-allow-ssh \
  --network=mynetwork \
  --direction=INGRESS \
  --priority=65534 \
  --allow=tcp:22 \
  --source-ranges=0.0.0.0/0
```

#### Why `--source-ranges=10.128.0.0/9` is used for `mynetwork-allow-custom`

In the Cloud Console lab UI, you are not asked to enter an IP range because **Cloud Console auto-populates `10.128.0.0/9` behind the scenes** when you check `mynetwork-allow-custom`. Since `gcloud compute networks create` does not create firewall rules automatically, you pass this Console default explicitly in the CLI:

- **`10.0.0.0/8` split:** GCP splits the private `10.0.0.0/8` block in half—`10.0.0.0/9` (`10.0.0.0` – `10.127.255.255`) is left unused by auto-mode VPCs, while **`10.128.0.0/9` (`10.128.0.0` – `10.255.255.255`) is reserved exclusively for auto-mode VPC subnets**.
- **Covers all regions at once:** Every auto-mode regional subnet gets a `/20` block carved from `10.128.0.0/9`. Using `10.128.0.0/9` allows VM-to-VM internal communication across all current and future GCP regions in one rule.
- **Excludes external traffic:** Traffic targeting a VM's **external IP** does not originate inside `10.128.0.0/9`, so it does not match `mynetwork-allow-custom` (which is why deleting `mynetwork-allow-icmp` in Task 3 blocks external pings while internal pings still work).

You can confirm the rule configuration after creation:

```bash
gcloud compute firewall-rules describe mynetwork-allow-custom \
  --format="yaml(name,network,direction,priority,sourceRanges,allowed)"
```

### 2.3 Explore the auto-created subnets and routes

List all auto-created regional subnets, or filter specifically for `REGION_1` and `REGION_2` (all generated CIDRs will fall within `10.128.0.0/9`):

```bash
# List all subnets in mynetwork
gcloud compute networks subnets list --network=mynetwork

# Filter for Region 1 and Region 2 IP ranges
gcloud compute networks subnets list \
  --network=mynetwork \
  --filter="region:($REGION_1 $REGION_2)" \
  --format="table(name,region,ipCidrRange)"

# Inspect routes created for mynetwork
gcloud compute routes list --filter="network:mynetwork"
```

### 2.4 Create VM instances in Region 1 and Region 2

Because `default` was deleted, you must pass `--network=mynetwork`. Specifying `--zone` automatically selects the corresponding regional subnet in `mynetwork`.

```bash
# VM in Region 1 / Zone 1
gcloud compute instances create mynet-us-vm \
  --zone="$ZONE_1" \
  --machine-type=e2-micro \
  --network=mynetwork

# VM in Region 2 / Zone 2
gcloud compute instances create mynet-r2-vm \
  --zone="$ZONE_2" \
  --machine-type=e2-micro \
  --network=mynetwork
```

### 2.5 Record the internal and external IPs of `mynet-r2-vm`

```bash
gcloud compute instances list
```

Optionally, store `mynet-r2-vm`'s internal and external IP addresses in variables for convenience:

```bash
export R2_INTERNAL_IP=$(gcloud compute instances describe mynet-r2-vm \
  --zone="$ZONE_2" \
  --format="value(networkInterfaces[0].networkIP)")

export R2_EXTERNAL_IP=$(gcloud compute instances describe mynet-r2-vm \
  --zone="$ZONE_2" \
  --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

echo "mynet-r2-vm Internal IP: $R2_INTERNAL_IP"
echo "mynet-r2-vm External IP: $R2_EXTERNAL_IP"
```

---

## Task 3: Explore Connectivity for VM Instances

> **Tip:** Open a second local/Cloud Shell tab to run `gcloud compute firewall-rules delete` commands while staying inside the `mynet-us-vm` SSH session, **or** run the `ping` tests from your local shell using `gcloud compute ssh ... --command="..."`. Both approaches are shown below.

### 3.1 Verify baseline connectivity (SSH + Internal & External Ping)

Connect to `mynet-us-vm`:

```bash
gcloud compute ssh mynet-us-vm --zone="$ZONE_1"
```

*(Note: This succeeds because `mynetwork-allow-ssh` permits `tcp:22` from `0.0.0.0/0`. `gcloud compute ssh` automatically generates and registers your SSH key in project/instance metadata or OS Login.)*

Inside the `mynet-us-vm` terminal, test ICMP connectivity to `mynet-r2-vm`:

```bash
# Test internal IP (allowed by mynetwork-allow-custom)
ping -c 3 <MYNET_R2_VM_INTERNAL_IP>

# Test external IP (allowed by mynetwork-allow-icmp)
ping -c 3 <MYNET_R2_VM_EXTERNAL_IP>
```

**Expected result:** Both pings succeed with `0% packet loss`.

> **Check Question:** *Which firewall rule allows the ping to `mynet-r2-vm`'s external IP address?*
> **Answer:** **`mynetwork-allow-icmp`** (because external IP traffic arrives via the public IP, outside the `10.128.0.0/9` source range covered by `mynetwork-allow-custom`).

---

### 3.2 Remove `mynetwork-allow-icmp` and test connectivity

In a separate terminal (Cloud Shell / local terminal), delete `mynetwork-allow-icmp`:

```bash
gcloud compute firewall-rules delete mynetwork-allow-icmp --quiet
```

From the `mynet-us-vm` SSH session (or via `--command`), ping both IPs again:

```bash
# Internal IP ping: STILL SUCCEEDS (covered by mynetwork-allow-custom)
ping -c 3 <MYNET_R2_VM_INTERNAL_IP>

# External IP ping: FAILS with 100% packet loss
ping -c 3 <MYNET_R2_VM_EXTERNAL_IP>
```

*(Non-interactive alternative from your local shell:)*
```bash
gcloud compute ssh mynet-us-vm --zone="$ZONE_1" --command="ping -c 3 $R2_INTERNAL_IP"
gcloud compute ssh mynet-us-vm --zone="$ZONE_1" --command="ping -c 3 $R2_EXTERNAL_IP"
```

**Expected result:**
- Internal IP: **Succeeds** (`mynetwork-allow-custom` still allows all protocols from `10.128.0.0/9`).
- External IP: **100% packet loss** (blocked by implied `deny-all-ingress` after `mynetwork-allow-icmp` was deleted).

---

### 3.3 Remove `mynetwork-allow-custom` and test connectivity

In your local/Cloud Shell terminal, delete `mynetwork-allow-custom`:

```bash
gcloud compute firewall-rules delete mynetwork-allow-custom --quiet
```

From the `mynet-us-vm` SSH session, test the internal IP again:

```bash
# Internal IP ping: FAILS with 100% packet loss
ping -c 3 <MYNET_R2_VM_INTERNAL_IP>
```

**Expected result:** **100% packet loss** because internal subnet-to-subnet traffic (`10.128.0.0/9`) is no longer permitted.

Close the `mynet-us-vm` SSH session:

```bash
exit
```

---

### 3.4 Remove `mynetwork-allow-ssh` and test connectivity

From your local/Cloud Shell terminal, delete `mynetwork-allow-ssh`:

```bash
gcloud compute firewall-rules delete mynetwork-allow-ssh --quiet
```

Attempt to SSH back into `mynet-us-vm`:

```bash
gcloud compute ssh mynet-us-vm --zone="$ZONE_1"
```

**Expected result:** The SSH connection hangs and fails/times out because `tcp:22` ingress is now blocked by the implied `deny-all-ingress` rule.

---

## Task 4: Review Summary

| Firewall Rule | Allows | Source Range | Impact When Deleted |
| :--- | :--- | :--- | :--- |
| `mynetwork-allow-icmp` | `icmp` (ping) | `0.0.0.0/0` | External IP ping fails (`100% packet loss`); internal IP ping still works via `allow-custom`. |
| `mynetwork-allow-custom` | `all` (TCP/UDP/ICMP) | `10.128.0.0/9` | Internal IP ping between VMs in `mynetwork` fails (`100% packet loss`). |
| `mynetwork-allow-ssh` | `tcp:22` | `0.0.0.0/0` | SSH (`gcloud compute ssh` / Console SSH-in-browser) fails to connect. |
| `mynetwork-allow-rdp` | `tcp:3389` | `0.0.0.0/0` | RDP access to Windows VMs would fail. |
| *Implied `deny-all-ingress`* | Deny all ingress | `0.0.0.0/0` (priority `65535`) | Blocks any ingress not matched by a higher-priority allow rule. |
| *Implied `allow-all-egress`* | Allow all egress | `0.0.0.0/0` (priority `65535`) | Permits outbound traffic from VMs unless overridden by a higher-priority deny rule. |

---

## Optional Cleanup

If you want to tear down the lab resources after finishing:

```bash
# Delete VM instances
gcloud compute instances delete mynet-us-vm --zone="$ZONE_1" --quiet
gcloud compute instances delete mynet-r2-vm --zone="$ZONE_2" --quiet

# Delete any remaining firewall rules on mynetwork (e.g., mynetwork-allow-rdp)
gcloud compute firewall-rules delete mynetwork-allow-rdp --quiet

# Delete the mynetwork VPC
gcloud compute networks delete mynetwork --quiet
```
