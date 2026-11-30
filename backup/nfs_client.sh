#!/bin/bash
# nfs_client.sh -- on db1, db2 (and rac1, rac2), as root: /backup of em1 mounted here (backup/nfs_server.sh there
# first) -- docs/ODIGIES_BACKUP.md:
#
#   sudo bash ~/nfs_client.sh
#
# The options of Oracle for RMAN on NFS (hard: a backup waits, never a half file; 1 MB reads and writes; NFS 4.2);
# _netdev,nofail: the host starts also when em1 is off (the backups then fail and say so; the database does not).
# A check: oracle (54321) writes there.
set -euo pipefail
EM=${EM_IP:-192.168.178.236}
MNT=/backup
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0"
case $(hostname -s) in db1|db2|db3|dbdr|rac1|rac2) ;; *) die "this is $(hostname): nfs_client.sh is for db1, db2, db3, dbdr, rac1, rac2" ;; esac
[ "$(id -u oracle 2>/dev/null)" = 54321 ] || die "the user oracle is not 54321 here: it would not own its backups on em1"
dnf -y -q install nfs-utils >/dev/null
mkdir -p "$MNT"
# x-systemd.automount: mounted at the first use, whenever em1 is up (after a power cut the hosts may start before em1:
# a plain mount stayed away until a mount -a by hand, and the backups failed till then)
OPTS="rw,hard,rsize=1048576,wsize=1048576,timeo=600,vers=4.2,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30"
DIR=BANK
case $(hostname -s) in
  # RAC: the folder of BANKRAC; actimeo=0 (no cache of the attributes: both nodes see the same backup pieces at once;
  # Oracle wants it on NFS for a RAC database, else ORA-27054)
  rac1|rac2) DIR=BANKRAC; OPTS="$OPTS,actimeo=0" ;;
esac
sed -i "\\#[[:space:]]${MNT}[[:space:]]#d" /etc/fstab
echo "$EM:$MNT $MNT nfs $OPTS 0 0" >> /etc/fstab
systemctl daemon-reload
AUTO=$(systemd-escape -p --suffix=automount "$MNT")
# (a plain mount of before, without the automount: away first -- the automount does not start on a mount point)
if findmnt -n -t nfs,nfs4 "$MNT" >/dev/null && ! findmnt -n -t autofs "$MNT" >/dev/null; then
  umount "$MNT" || die "$MNT is busy: nothing on it may run (lsof $MNT), then again"
fi
systemctl restart "$AUTO" || die "the automount $AUTO did not start (journalctl -u $AUTO)"
ls "$MNT/$DIR" >/dev/null 2>&1 || die "em1 does not share $MNT (on em1: sudo bash ~/nfs_server.sh)"
# (RAC, mounted before without actimeo=0 -- the kernel shows it as acregmax=0: mounted again, by the next use)
if [ "$DIR" = BANKRAC ] && ! findmnt -n -t nfs,nfs4 -o OPTIONS "$MNT" | grep -q 'acregmax=0'; then
  umount -t nfs,nfs4 "$MNT" || die "$MNT is busy: nothing on it may run (lsof $MNT), then again"
  ls "$MNT/$DIR" >/dev/null
fi
runuser -u oracle -- bash -c "f=$MNT/$DIR/.check-\$(hostname -s); date > \"\$f\" && rm -f \"\$f\"" \
  || die "oracle cannot write in $MNT/$DIR"
NEXT=rman_setup.sh
[ "$DIR" = BANKRAC ] && NEXT=rman_setup_rac.sh
echo "== $MNT of em1 here: $(df -h --output=size,avail "$MNT" | tail -1). Next: sudo bash ~/$NEXT"
