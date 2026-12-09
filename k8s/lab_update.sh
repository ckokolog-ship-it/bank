#!/bin/bash
# lab_update.sh -- after a merge, everything at once, on forms1, as chris: for each project git pull; what changed of
# it built and taken to k3s (its own ship.sh) and to the DR site (appdr); deployed there (its own deploy.sh, through
# ssh: the password of sudo once a machine, not once an application); the mini market its database and its mm-api of
# forms1 too, when they changed; the databases of the bank (Data Guard: BK_DB; RAC: BK_RAC), of PROPO (PROPO_DB) and
# of the book of income and expenses (esoda-exoda: EE_DB) and of the appointments (ranteuou: RV_DB), when their db/ changed; at the end every application asked whether it answers. docs/ODIGIES_ERGASTIRIO.md §13.
#
#   sudo install -m 755 ~oracle/bank/k8s/lab_update.sh /usr/local/bin/lab_update
#                                    once (the home of oracle: chris may not read it); then it keeps itself new
#   lab_update                       all the projects, the lab and the DR site
#   lab_update mm wheel              only these (bank mm propo cafe wheel ee rv; a newer name: after its own update)
#   lab_update --no-dr               not to appdr (e.g. the DR site off)
#   lab_update --force mm            built and deployed though nothing changed
#   lab_update --check               only the answers of the applications
#
# A project that did not change since its last deploy here (~/.lab_update/<project>: the commit; a pull by hand or a
# deploy that failed half-way: deployed the next time) is left as it is. Passwords: only those of sudo (here, and on k3s1 and appdr, once
# each); none is written anywhere. The ssh keys of chris to the nodes: as for every ship.sh (ODIGIES_ERGASTIRIO §11.3).
set -uo pipefail
LAB=192.168.178.211                          # k3s1: the server of the cluster of the lab
LAB_NODES=(192.168.178.211 192.168.178.212 192.168.178.213)
DR=192.168.182.211                           # appdr: the cluster of one node of the DR site
ORA=$(getent passwd oracle | cut -d: -f6)
ME=$(id -un)
HOME_ME=$(getent passwd "$ME" | cut -d: -f6)
die() { echo "== $*" >&2; exit 1; }

# the projects: name, its folder, the owner of the folder, its ship.sh, the folder of deploy.sh on the node, to the
# DR site or not, its address and what answers there (path, port)
declare -A DIR OWN SHIP KDIR TO_DR PORT PATH_OK
add() { DIR[$1]=$2; OWN[$1]=$3; SHIP[$1]=$4; KDIR[$1]=$5; TO_DR[$1]=$6; PORT[$1]=$7; PATH_OK[$1]=$8; }
add bank  "$ORA/bank"             oracle "k8s/ship_image.sh" bank-k8s     yes 80   /api/health
add mm    "$ORA/mini-market"      oracle "k3s/ship.sh"       mm-k3s       yes 8300 /api/health
add propo "$ORA/PROPOApplication" oracle "k3s/ship.sh"       propo-k3s    yes 3000 /
add cafe  "$HOME_ME/cafe-pos"     "$ME"  "k3s/ship.sh"       cafe-k3s     no  8100 /
add wheel "$HOME_ME/wheellab"     "$ME"  "k3s/ship.sh"       wheellab-k3s yes 8200 /
add ee    "$ORA/esoda-exoda"      oracle "k3s/ship.sh"       ee-k3s       yes 8600 /api/health
add rv    "$ORA/ranteuou"         oracle "k3s/ship.sh"       rv-k3s       yes 8700 /api/health
ALL=(bank mm propo cafe wheel ee rv)

WANT=()
UNKNOWN=()
DO_DR=1
FORCE=
CHECK_ONLY=
for a in "$@"; do
  case $a in
    --no-dr) DO_DR= ;;
    --force) FORCE=1 ;;
    --check) CHECK_ONLY=1 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    bank|mm|propo|cafe|wheel|ee|rv) WANT+=("$a") ;;
    # a name this copy does not know: maybe a project of a newer one (said after the update of itself, below)
    [a-z]*) UNKNOWN+=("$a") ;;
    *) die "unknown: $a (bank mm propo cafe wheel ee rv, --no-dr, --force, --check)" ;;
  esac
done
[ ${#WANT[@]} -gt 0 ] || WANT=("${ALL[@]}")
[ "$(hostname -s)" = forms1 ] || die "this is $(hostname): lab_update.sh runs on forms1"
[ "$ME" != root ] || die "as chris, not as root (sudo is asked when needed): bash $0 $*"

# more addresses of a project to ask, besides its own: (project, name, port, path) -- the page of the customer of
# the deliveries of the mini market (its own gateway, track-gw: k3s/track-gw.yaml)
EXTRA=('mm track 8500 /track/')
# an address: 200 (a redirect followed), asked again for up to a minute -- a pod just deployed may still be
# starting (ContainerCreating)
probe() {
  local code i
  for i in 1 2 3 4 5 6 7; do
    code=$(curl -s -o /dev/null -L --max-time 10 -w '%{http_code}' "$1")
    [ "$code" = 200 ] && break
    [ "$i" -lt 7 ] && sleep 10
  done
  echo "$code"
}

# every application asked: 200 (a redirect followed) is OK
check() {
  local fails=0 p where host code e ep en eport epath url name
  echo
  echo "== the applications"
  for where in lab dr; do
    [ "$where" = dr ] && [ -z "$DO_DR" ] && continue
    host=$LAB; [ "$where" = dr ] && host=$DR
    for p in "${WANT[@]}"; do
      [ "$where" = dr ] && [ "${TO_DR[$p]}" != yes ] && continue
      [ "${PORT[$p]}" = - ] && continue                       # (nothing of it to ask: only a database)
      for e in "$p $p ${PORT[$p]} ${PATH_OK[$p]}" "${EXTRA[@]}"; do
        read -r ep en eport epath <<< "$e"
        [ "$ep" = "$p" ] || continue
        url="http://$host:$eport$epath"
        name=$p; [ "$en" != "$p" ] && name="$p/$en"
        code=$(probe "$url")
        if [ "$code" = 200 ]; then printf '   %-4s %-9s OK    %s\n' "$where" "$name" "$url"
        else printf '   %-4s %-9s FAIL  %s (%s)\n' "$where" "$name" "$url" "$code"; fails=$((fails + 1)); fi
      done
    done
  done
  if [ "$fails" = 0 ]; then echo "== all answer"; else echo "== $fails do not answer"; fi
  return "$fails"
}
if [ -n "$CHECK_ONLY" ]; then
  [ ${#UNKNOWN[@]} -eq 0 ] || die "unknown: ${UNKNOWN[*]} (bank mm propo cafe wheel ee rv)"
  check; exit $?
fi

# sudo here: its password once, at the start, kept alive while this runs (a long build: it would time out, and a
# question of sudo later in the middle was missed: "a password is required", a project left out by mistake)
sudo -v || die "sudo: its password (of $ME here)"
( while sleep 50; do sudo -n -v 2>/dev/null || exit; done ) &
KEEP=$!
trap 'kill "$KEEP" 2>/dev/null' EXIT

as_owner() { local o=$1; shift; if [ "$o" = "$ME" ]; then "$@"; else sudo -u "$o" "$@"; fi; }

# itself first: the bank pulled whatever was asked (this script is in it), its copy in /usr/local/bin made the same,
# and that one run at once with the same words (a lab_update mm never pulled the bank: an old copy ran on and on)
SELF=/usr/local/bin/lab_update
if [ -z "${LAB_UPDATE_NEW:-}" ]; then
  LAB_BANK_OLD=$(as_owner oracle git -C "${DIR[bank]}" rev-parse HEAD)
  export LAB_BANK_OLD
  as_owner oracle git -C "${DIR[bank]}" pull -q --ff-only || die "bank: git pull failed (git -C ${DIR[bank]} status)"
  if [ -f "$SELF" ] && ! sudo cmp -s "${DIR[bank]}/k8s/lab_update.sh" "$SELF"; then
    sudo install -m 755 "${DIR[bank]}/k8s/lab_update.sh" "$SELF"
    echo "== lab_update: a new version in $SELF, run now"
    kill "$KEEP" 2>/dev/null
    LAB_UPDATE_NEW=1 exec "$SELF" "$@"
  fi
fi
[ ${#UNKNOWN[@]} -eq 0 ] || die "unknown: ${UNKNOWN[*]} (bank mm propo cafe wheel ee rv, --no-dr, --force, --check)"

# 1. git pull: what changed of each
declare -A CHANGED FILES TAG_LAB TAG_DR HEAD_OF
STATE=$HOME_ME/.lab_update                   # the commit of each project deployed last, by this script
mkdir -p "$STATE" && chmod 700 "$STATE"
echo "== git pull"
for p in "${WANT[@]}"; do
  d=${DIR[$p]}
  if ! sudo -n test -d "$d/.git"; then echo "   $p: no $d (left out)"; continue; fi
  old=$(as_owner "${OWN[$p]}" git -C "$d" rev-parse HEAD)
  [ "$p" = bank ] && [ -n "${LAB_BANK_OLD:-}" ] && old=$LAB_BANK_OLD       # (pulled above already)
  # since its last deploy, if known (else: since before this pull)
  if [ -s "$STATE/$p" ] && as_owner "${OWN[$p]}" git -C "$d" cat-file -e "$(cat "$STATE/$p")^{commit}" 2>/dev/null; then
    old=$(cat "$STATE/$p")
  fi
  # no deploy of it remembered yet: what it was before the pull is remembered first -- a deploy that fails below
  # (e.g. the password of appdr not given) is then deployed the next time, not lost as «as it was»
  [ -s "$STATE/$p" ] || echo "$old" > "$STATE/$p"
  if ! as_owner "${OWN[$p]}" git -C "$d" pull -q --ff-only; then die "$p: git pull failed (a change of its own there? git -C $d status)"; fi
  new=$(as_owner "${OWN[$p]}" git -C "$d" rev-parse HEAD)
  HEAD_OF[$p]=$new
  if [ "$old" != "$new" ]; then
    FILES[$p]=$(as_owner "${OWN[$p]}" git -C "$d" diff --name-only "$old" "$new")
    CHANGED[$p]=1
    echo "   $p: ${old:0:7} -> ${new:0:7} ($(echo "${FILES[$p]}" | wc -l) files)"
  elif [ -n "$FORCE" ]; then
    FILES[$p]=; CHANGED[$p]=1; echo "   $p: as it was (--force: again)"
  else
    echo "   $p: as it was"
  fi
done
GO=()
for p in "${WANT[@]}"; do [ -n "${CHANGED[$p]:-}" ] && GO+=("$p"); done
if [ ${#GO[@]} -eq 0 ]; then echo "== nothing changed"; check; exit $?; fi

changed_in() { [ -n "$FORCE" ] || echo "${FILES[$1]}" | grep -q "^$2"; }

# 2. what lives on forms1: the database of the mini market, its mm-api; the bank: by hand (its forms, its database)
if [ -n "${CHANGED[mm]:-}" ]; then
  if changed_in mm db/; then
    echo "== the mini market: its database (INSTALL.sql, /@MM_DB)"
    out=$(sudo -iu oracle bash -c "cd '${DIR[mm]}/db' && NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus -s /@MM_DB @INSTALL.sql < /dev/null" 2>&1)
    echo "$out" | tail -3 | sed 's/^/   /'
    echo "$out" | grep -q '== MM INSTALL OK' || die "the database of the mini market: not OK (above); nothing deployed"
  fi
  if changed_in mm api/; then
    echo "== the mini market: mm-api of forms1"
    sudo "${DIR[mm]}/api/install_service.sh" 2>&1 | tail -2 | sed 's/^/   /'
  fi
fi
# the databases of the bank and of PROPO, through the names of the wallet of the Forms domain (no password: as
# MM_DB): the bank in the primary of Data Guard (BK_DB, bank_rw: its standbys, db2 and dbdr, get it by redo) and
# in the RAC (BK_RAC, bank_rac: a copy of its own, when the domain has that name); PROPO in PROPOPDB (PROPO_DB,
# propo_rw, when the domain has it). A name missing: said, and how to add it once. Not the Windows PC: there
# by hand (the PR says how)
TNS=${DOMAIN_HOME:-/u01/app/oracle/config/domains/forms_domain}/config/fmwconfig/tnsnames.ora
has_alias() { sudo -n grep -Eq "^[[:space:]]*$1[[:space:]]*=" "$TNS" 2>/dev/null; }
run_sql() {  # run_sql <project> <alias> <script> <the line that says OK>
  local out
  out=$(sudo -iu oracle bash -c "cd '${DIR[$1]}/db' && NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus -s /@$2 @$3 < /dev/null" 2>&1)
  echo "$out" | tail -3 | sed 's/^/   /'
  echo "$out" | grep -q "$4" || die "$1: $3 in /@$2 not OK (above); nothing deployed"
}
if [ -n "${CHANGED[bank]:-}" ] && changed_in bank db/; then
  for a in BK_DB BK_RAC; do
    if has_alias "$a"; then
      echo "== the bank: its database /@$a (INSTALL.sql)"
      run_sql bank "$a" INSTALL.sql '== BANK INSTALL OK'
    else
      echo "   [!] the bank: no $a in $TNS -- once, as oracle:"
      [ "$a" = BK_RAC ] && echo "       cd ~/bank && ALIAS=BK_RAC SECTION=bankrac DBHOST=rac-scan.home.lan SERVICE=bank_rac bash forms/bk_wallet.sh"
      [ "$a" = BK_DB ] && echo "       forms/bk_wallet.sh, then dg/apps_forms.sh"
    fi
  done
fi
if [ -n "${CHANGED[propo]:-}" ] && changed_in propo db/; then
  if has_alias PROPO_DB; then
    echo "== PROPO: its database /@PROPO_DB (PROPO_SCHEMA.sql)"
    run_sql propo PROPO_DB PROPO_SCHEMA.sql '== PROPO: the tables'
  else
    echo "   [!] PROPO: no PROPO_DB in $TNS -- once, as oracle:"
    echo "       cd ~/bank && ALIAS=PROPO_DB SECTION=propo DBUSER=propo DBHOST=192.168.178.221 SERVICE=propo_rw bash forms/bk_wallet.sh"
    echo "       cd ~/bank && ALIAS=PROPO_DB SERVICE=propo_rw CHECK=propo_ticket bash dg/apps_forms.sh   (db1 and db2)"
    echo "       (else by hand: sqlplus propo@PROPOPDB @db/PROPO_SCHEMA.sql on db1)"
  fi
fi
# the book of income and expenses in EEPDB (EE_DB, ee_rw: the primary of Data Guard; its standbys get it by redo).
# Without its name in the wallet: said, and not remembered as done (the next lab_update tries again)
EE_MISSED=
if [ -n "${CHANGED[ee]:-}" ] && changed_in ee db/; then
  if has_alias EE_DB; then
    echo "== the book of income and expenses: its database /@EE_DB (INSTALL.sql)"
    run_sql ee EE_DB INSTALL.sql '== EE INSTALL OK'
  else
    EE_MISSED=1
    echo "   [!] esoda-exoda: no EE_DB in $TNS -- once, as oracle (the password of EE: asked, kept only in the wallet):"
    echo "       cd ~/bank && ALIAS=EE_DB SECTION=ee DBUSER=ee DBHOST=192.168.178.221 SERVICE=ee_rw bash forms/bk_wallet.sh"
    echo "       cd ~/bank && ALIAS=EE_DB SERVICE=ee_rw CHECK=ee_entry bash dg/apps_forms.sh   (db1 and db2)"
    echo "       (else by hand: cd ~/esoda-exoda/db && sqlplus ee@//192.168.178.221:1521/ee_rw @INSTALL.sql)"
  fi
fi
# the appointments in RVPDB (RV_DB, rv_rw: as EE_DB). Without its name in the wallet: said, not remembered as done
RV_MISSED=
if [ -n "${CHANGED[rv]:-}" ] && changed_in rv db/; then
  if has_alias RV_DB; then
    echo "== the appointments: their database /@RV_DB (INSTALL.sql)"
    run_sql rv RV_DB INSTALL.sql '== RV INSTALL OK'
  else
    RV_MISSED=1
    echo "   [!] ranteuou: no RV_DB in $TNS -- once, as oracle (the password of RV: asked, kept only in the wallet):"
    echo "       cd ~/bank && ALIAS=RV_DB SECTION=rv DBUSER=rv DBHOST=192.168.178.221 SERVICE=rv_rw bash forms/bk_wallet.sh"
    echo "       cd ~/bank && ALIAS=RV_DB SERVICE=rv_rw CHECK=rv_appt bash dg/apps_forms.sh   (db1 and db2)"
    echo "       (else by hand: cd ~/ranteuou/db && sqlplus rv@//192.168.178.221:1521/rv_rw @INSTALL.sql)"
  fi
fi
if [ -n "${CHANGED[bank]:-}" ] && changed_in bank reports/; then
  # (the .rdf of the Reports Server were compiled against the package of before: an old one with a new BK_REPORT
  # is REP-1247, uncompiled program units)
  echo "== [!] the bank: its reports/ changed -- those by hand, as oracle with X11 (a screen):"
  echo "   cd ~/bank/reports && ./build_reports.sh"
fi
if [ -n "${CHANGED[bank]:-}" ] && changed_in bank forms/; then
  echo "== [!] the bank: its forms/ changed -- those by hand (they need a screen: a session as oracle with X11,"
  echo "   ~/bank/forms/build_forms.sh; the reports ~/bank/reports/build_reports.sh)"
fi
if { [ -n "${CHANGED[bank]:-}" ] && changed_in bank db/; } || { [ -n "${CHANGED[mm]:-}" ] && changed_in mm db/; }; then
  echo "== [!] the Windows PC has databases of its own (FREEPDB1): there by hand, INSTALL.sql (the PR says how)"
fi

DR_MISSED=
# the account of the mini market at the bank (its ledger, its payroll, the shared users: mini-market api/erp_link.sh
# writes it): to k3s too (its Secret mm-gl), when it is new since the last time it went
GL_FILE=/u01/app/oracle/mm-api/gl.properties
declare -A OPTS
if [ -n "${CHANGED[mm]:-}" ] && sudo -n test -f "$GL_FILE" && { [ ! -f "$STATE/mm-gl" ] || sudo -n test "$GL_FILE" -nt "$STATE/mm-gl"; }; then
  OPTS[mm]=--gl
  echo "== the mini market: its account at the bank (gl.properties) to k3s too"
fi
if [ -n "${CHANGED[mm]:-}" ] && ! sudo -n test -f "$GL_FILE"; then
  echo "   [!] the mini market has no account at the bank (ledger, payroll, shared users) -- once:"
  echo "       sudo ${DIR[mm]}/api/erp_link.sh   (then lab_update --force mm)"
fi
# the links of the book of income and expenses (esoda-exoda api/ee_link.sh writes them): to k3s too (its Secret
# ee-link), when they are new since the last time they went
LINK_FILE=/etc/ee-api/link.properties
if [ -n "${CHANGED[ee]:-}" ] && sudo -n test -f "$LINK_FILE" && { [ ! -f "$STATE/ee-link" ] || sudo -n test "$LINK_FILE" -nt "$STATE/ee-link"; }; then
  OPTS[ee]=--link
  echo "== the book of income and expenses: its links (link.properties) to k3s too"
fi
if [ -n "${CHANGED[ee]:-}" ] && ! sudo -n test -f "$LINK_FILE"; then
  echo "   [!] the book of income and expenses has no links (the Z, the payroll, the bank) -- once:"
  echo "       sudo ${DIR[ee]}/api/ee_link.sh   (then lab_update --force ee)"
fi
# 3. built and taken to the nodes: the lab, then the DR site (the same image, not built again)
tag_of() { sed -n 's/.*deploy\.sh \([0-9a-f]\{4,40\}\).*/\1/p' | tail -1; }
# what was built: the images its ship named ("== the image X", "== the images X, Y")
built_of() { sed -n 's/^== the images\{0,1\} \([^(]*[^ (]\).*/\1/p' | paste -sd' ' -; }
for p in "${GO[@]}"; do
  [ "${SHIP[$p]}" = - ] && continue                         # (not on k3s: its database only, above)
  echo "== $p: built and taken to k3s (${LAB_NODES[*]}): the jar, the image (some minutes)"
  t0=$SECONDS
  # shellcheck disable=SC2086
  out=$(sudo "${DIR[$p]}/${SHIP[$p]}" ${OPTS[$p]:-} "${LAB_NODES[@]}" 2>&1) || { echo "$out" | tail -8; die "$p: ship failed"; }
  TAG_LAB[$p]=$(echo "$out" | tag_of)
  [ -n "${TAG_LAB[$p]}" ] || { echo "$out" | tail -8; die "$p: no tag from its ship"; }
  echo "   built: $(echo "$out" | built_of) ($((SECONDS - t0))s; commit ${TAG_LAB[$p]})"
  if [ -n "$DO_DR" ] && [ "${TO_DR[$p]}" = yes ]; then
    echo "== $p: to appdr ($DR): the same image, not built again"
    # shellcheck disable=SC2086
    if out=$(sudo "${DIR[$p]}/${SHIP[$p]}" --no-build ${OPTS[$p]:-} "$DR" 2>&1); then TAG_DR[$p]=$(echo "$out" | tag_of)
    else echo "$out" | tail -5 | sed 's/^/   /'; echo "   [!] $p: not to appdr (is it on? --no-dr to leave it)"; DR_MISSED=1; fi
  fi
done

# 4. deployed: one ssh to each machine, all of its applications (sudo there: its password once)
deploy() {
  local host=$1 name=$2 cmd='' p t
  shift 2
  for p in "$@"; do
    if [ "$name" = appdr ]; then t=${TAG_DR[$p]:-}; else t=${TAG_LAB[$p]:-}; fi
    [ -n "$t" ] || continue
    cmd+="echo '== $p $t'; ~$ME/${KDIR[$p]}/deploy.sh $t || exit 1; "
  done
  [ -n "$cmd" ] || return 0
  echo
  echo "== deploy on $name ($host): NOW the password of sudo of $ME there (it waits ~5 minutes)"
  ssh -t "$ME@$host" "sudo bash -c \"$cmd\"" || die "deploy on $name failed (above)"
}
deploy "$LAB" k3s1 "${GO[@]}"
[ -n "$DO_DR" ] && deploy "$DR" appdr "${GO[@]}"

# 5. do they answer; deployed everywhere: remembered (with --no-dr or appdr missed: not, the next run again)
check
rc=$?
if [ -z "$DR_MISSED" ] && [ -n "$DO_DR" ]; then
  for p in "${GO[@]}"; do
    [ "$p" = ee ] && [ -n "$EE_MISSED" ] && continue
    [ "$p" = rv ] && [ -n "$RV_MISSED" ] && continue
    echo "${HEAD_OF[$p]}" > "$STATE/$p"
  done
  [ -n "${OPTS[mm]:-}" ] && touch "$STATE/mm-gl"
  [ -n "${OPTS[ee]:-}" ] && touch "$STATE/ee-link"
fi
exit "$rc"
