# Backups

## What is getting backed up

We back up the vm disk, which automatically brings in carlos' database and this is much cheaper. (Cheaper because there is no backup script needed, and no seperate storage bucket to look after, plus db comes along for free) **privacy note** this does mean backups do include peoples discord chats so this should be treated as such, so treat the whole backup like the database.

> Schedules sit in their own tab inside `Compute Engine` -> `Snapshots` -> `Snapshot Schedules`

Scheduled backups are set to run daily at 13:00 UTC, each kept for 14 days stored in us-west1. Costs only a few cents a month (hopefully free tier?) 

> Audit by checking `Billing` -> `Reports`

## Restore

+ `Compute Engine` -> `Snapshots` -> pick a snapshot -> **Create disk** (same zone as the VM)
+ Attach it to the VM (`VM instance` -> the VM -> **Edit** -> **Attach existing disk**), then on the VM:
  ```sh
    sudo mkdir -p /mnt/restore
    sudo mount /dev/disk/by-id/google-RESTORE_DISK_NAME-part1 /mnt/restore
    sudo systemctl stop carlos
    sudo cp /mnt/restore/var/lib/carlos/carlos.db* /var/lib/carlos/
    sudo chown carlos:carlos /var/lib/carlos/carlos.db*
    sudo systemctl start carlos
    sudo umount /mnt/restore
  ```
+ Detach the restore disk from the VM and delete it

Last restore test: never. Testing after cutover [Issue #6](https://github.com/parkerfreestone/carlos/issues/6) 👍
