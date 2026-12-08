# Create and Manage Cloud Storage Buckets and Encryption (CBL005) — End-to-End CLI Guide (MOP)

This document provides the complete end-to-end `gcloud storage` CLI Method of Procedure (MOP) for **CBL005: Create and Manage Cloud Storage Buckets and Encryption**—covering bucket creation with fine-grained ACLs and CSEK enabled, object ACL management, Customer-Supplied Encryption Keys (CSEK) and key rotation, object lifecycle management, object versioning and recovery, and recursive directory synchronization (`rsync`).

---

## Prerequisites & Environment Setup

Set your lab project ID, assigned region, and a globally unique bucket name before running the steps below:

```bash
export PROJECT_ID="qwiklabs-gcp-01-66782f3bd75b"
export REGION="europe-west4"
export BUCKET_NAME_1="${PROJECT_ID}-store"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

---

## Task 1: Prepare the Lab Environment

### 1.1 Create the bucket with Fine-grained ACLs, Public Access Allowed, and CSEK Allowed

Create an encryption enforcement JSON file allowing Customer-Supplied Encryption Keys (`NotRestricted`), then create `gs://$BUCKET_NAME_1` in `$REGION` with fine-grained access control (`--no-uniform-bucket-level-access`) and public access prevention disabled (`--no-public-access-prevention`):

```bash
cat << 'EOF' > csek-allow.json
{
  "csekEnforcement": {
    "restrictionMode": "NotRestricted"
  }
}
EOF

gcloud storage buckets create "gs://$BUCKET_NAME_1" \
  --location="$REGION" \
  --no-uniform-bucket-level-access \
  --no-public-access-prevention \
  --encryption-enforcement-file=csek-allow.json
```

Verify the bucket name and configuration:

```bash
echo "$BUCKET_NAME_1"
gcloud storage buckets describe "gs://$BUCKET_NAME_1" \
  --format="yaml(name,location,iamConfiguration,encryption)"
```

### 1.2 Download the sample HTML file and make two copies

```bash
curl -s \
  https://hadoop.apache.org/docs/current/hadoop-project-dist/hadoop-common/ClusterSetup.html \
  > setup.html

cp setup.html setup2.html
cp setup.html setup3.html
ls -lh setup*.html
```

---

## Task 2: Access Control Lists (ACLs)

### 2.1 Upload `setup.html` and inspect its default ACL

```bash
gcloud storage cp setup.html "gs://$BUCKET_NAME_1/"
gcloud storage objects get-iam-policy "gs://$BUCKET_NAME_1/setup.html" > acl.txt
cat acl.txt
```

### 2.2 Set the object ACL to `private` and verify

```bash
gcloud storage objects update "gs://$BUCKET_NAME_1/setup.html" --predefined-acl=private
gcloud storage objects get-iam-policy "gs://$BUCKET_NAME_1/setup.html" > acl2.txt
cat acl2.txt
```

### 2.3 Grant public read access (`allUsers`) and verify

```bash
gcloud storage objects add-iam-policy-binding "gs://$BUCKET_NAME_1/setup.html" \
  --member="allUsers" \
  --role="roles/storage.legacyObjectReader"

gcloud storage objects get-iam-policy "gs://$BUCKET_NAME_1/setup.html" > acl3.txt
cat acl3.txt
```

You can also verify the public URL directly:

```bash
echo "Public URL: https://storage.googleapis.com/$BUCKET_NAME_1/setup.html"
curl -I "https://storage.googleapis.com/$BUCKET_NAME_1/setup.html"
```

### 2.4 Delete local `setup.html` and copy it back from the bucket

```bash
rm setup.html
ls
gcloud storage cp "gs://$BUCKET_NAME_1/setup.html" setup.html
```

---

## Task 3: Customer-Supplied Encryption Keys (CSEK)

### 3.1 Generate an AES-256 base64-encoded CSEK (`CSEK_KEY1`)

```bash
export CSEK_KEY1=$(python3 -c 'import base64, os; print(base64.b64encode(os.urandom(32)).decode())')
echo "$CSEK_KEY1"
```

### 3.2 Clear any default bucket encryption key and upload encrypted objects

```bash
gcloud storage buckets update "gs://$BUCKET_NAME_1" --clear-default-encryption-key

gcloud storage cp --encryption-key="$CSEK_KEY1" setup2.html "gs://$BUCKET_NAME_1/"
gcloud storage cp --encryption-key="$CSEK_KEY1" setup3.html "gs://$BUCKET_NAME_1/"
```

Verify both `setup2.html` and `setup3.html` report `customerEncryption` metadata:

```bash
gcloud storage objects describe "gs://$BUCKET_NAME_1/setup2.html" \
  --decryption-keys="$CSEK_KEY1" \
  --format="yaml(name,customerEncryption)"

gcloud storage objects describe "gs://$BUCKET_NAME_1/setup3.html" \
  --decryption-keys="$CSEK_KEY1" \
  --format="yaml(name,customerEncryption)"
```

### 3.3 Delete local files, download with `--decryption-keys`, and verify

```bash
rm setup*

gcloud storage cp --decryption-keys="$CSEK_KEY1" "gs://$BUCKET_NAME_1/setup*" ./

head -n 5 setup.html
head -n 5 setup2.html
head -n 5 setup3.html
```

*(Note: `setup.html` uses Google-managed encryption, while `setup2.html` and `setup3.html` are decrypted on download using `$CSEK_KEY1`.)*

---

## Task 4: Rotate CSEK Keys

### 4.1 Generate a second CSEK (`CSEK_KEY2`)

```bash
export CSEK_KEY2=$(python3 -c 'import base64, os; print(base64.b64encode(os.urandom(32)).decode())')
echo "$CSEK_KEY2"
```

### 4.2 Re-encrypt `setup2.html` with `CSEK_KEY2` (leave `setup3.html` on `CSEK_KEY1`)

```bash
gcloud storage objects update "gs://$BUCKET_NAME_1/setup2.html" \
  --decryption-keys="$CSEK_KEY1" \
  --encryption-key="$CSEK_KEY2"
```

### 4.3 Test downloading both objects using only `CSEK_KEY2`

```bash
# Succeeds: setup2.html was rotated to CSEK_KEY2
gcloud storage cp --decryption-keys="$CSEK_KEY2" "gs://$BUCKET_NAME_1/setup2.html" recover2.html

# Fails: setup3.html is still encrypted with CSEK_KEY1
gcloud storage cp --decryption-keys="$CSEK_KEY2" "gs://$BUCKET_NAME_1/setup3.html" recover3.html
```

**Expected result:** `recover2.html` downloads successfully, while `setup3.html` fails because `$CSEK_KEY2` does not match the key (`$CSEK_KEY1`) used to encrypt it.

---

## Task 5: Enable Lifecycle Management

### 5.1 View the current lifecycle policy

```bash
gcloud storage buckets describe "gs://$BUCKET_NAME_1" --format="json(lifecycle_config)"
```

### 5.2 Create `life.json` (delete objects older than 31 days)

```bash
cat << 'EOF' > life.json
{
  "rule": [
    {
      "action": {"type": "Delete"},
      "condition": {"age": 31}
    }
  ]
}
EOF
```

### 5.3 Apply and verify the lifecycle policy

```bash
gcloud storage buckets update "gs://$BUCKET_NAME_1" --lifecycle-file=life.json
gcloud storage buckets describe "gs://$BUCKET_NAME_1" --format="json(lifecycle_config)"
```

---

## Task 6: Enable Versioning and Recover an Older Object Version

### 6.1 Check and enable object versioning

```bash
# Check initial status (null = disabled)
gcloud storage buckets describe "gs://$BUCKET_NAME_1" --format="json(versioning_enabled)"

# Enable versioning
gcloud storage buckets update "gs://$BUCKET_NAME_1" --versioning

# Verify versioning is enabled (true)
gcloud storage buckets describe "gs://$BUCKET_NAME_1" --format="json(versioning_enabled)"
```

### 6.2 Create multiple versions of `setup.html`

Check the original file size, delete 5 lines twice, and upload after each edit with `-v` (`--print-created-message`):

```bash
ls -al setup.html

# Edit 1: remove 5 lines and upload
sed -i '1,5d' setup.html
gcloud storage cp -v setup.html "gs://$BUCKET_NAME_1"

# Edit 2: remove another 5 lines and upload
sed -i '1,5d' setup.html
gcloud storage cp -v setup.html "gs://$BUCKET_NAME_1"
```

### 6.3 List all versions and recover the oldest (original) version

```bash
gcloud storage ls -a "gs://$BUCKET_NAME_1/setup.html"
```

Store the **oldest** version URL (the first line listed, ending in `#<GENERATION_NUMBER>`) in `VERSION_NAME`:

```bash
export VERSION_NAME=$(gcloud storage ls -a "gs://$BUCKET_NAME_1/setup.html" | head -n 1)
echo "$VERSION_NAME"
```

Download the original version and verify its file size is larger than the trimmed local `setup.html`:

```bash
gcloud storage cp "$VERSION_NAME" recovered.txt
ls -al setup.html recovered.txt
```

---

## Task 7: Synchronize a Directory to a Bucket (`rsync`)

### 7.1 Create a nested directory structure and sync recursively

```bash
mkdir -p firstlevel/secondlevel
cp setup.html firstlevel/
cp setup.html firstlevel/secondlevel/

gcloud storage rsync ./firstlevel "gs://$BUCKET_NAME_1/firstlevel" --recursive
```

### 7.2 Verify the synced hierarchy in Cloud Storage

```bash
gcloud storage ls -r "gs://$BUCKET_NAME_1/firstlevel"
```

---

## Task 8: Review Summary

| Feature | Command / Flag | Purpose |
| :--- | :--- | :--- |
| **Fine-Grained ACLs** | `--no-uniform-bucket-level-access`, `objects update --predefined-acl=private`, `objects add-iam-policy-binding --member=allUsers` | Control object-level read/public access |
| **CSEK Encryption** | `--encryption-key`, `--decryption-keys` | Encrypt/decrypt objects with caller-managed AES-256 keys |
| **CSEK Rotation** | `objects update --decryption-keys="$CSEK_KEY1" --encryption-key="$CSEK_KEY2"` | Re-encrypt an object from an old key to a new key |
| **Lifecycle Policy** | `buckets update --lifecycle-file=life.json` | Automatically delete objects older than 31 days |
| **Versioning** | `buckets update --versioning`, `ls -a`, `cp gs://...#<GEN>` | Retain and restore previous versions of modified objects |
| **Directory Sync** | `gcloud storage rsync ./firstlevel gs://.../firstlevel --recursive` | Recursively synchronize local folders to a bucket |

---

## Optional Cleanup

If running outside a temporary lab and you want to remove the bucket and local test files:

```bash
# Delete the Cloud Storage bucket and all object versions
gcloud storage rm -r "gs://$BUCKET_NAME_1"

# Clean up local working files
rm -rf setup*.html recover*.html recovered.txt acl*.txt life.json csek-allow.json firstlevel
```
