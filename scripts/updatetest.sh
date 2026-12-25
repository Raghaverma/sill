#!/bin/zsh
# Puts a debug build of Sill through real updates from a server on this Mac, in about a minute: a good one, one that has to wait for the user,
# one that crashes, one that hangs, three that aren't what they say, and one that's waiting when Sill quits. It uses throwaway keys and a name of its own, so your Sill isn't involved.
# WHERE=/Applications tries it in that folder instead of a temporary one.
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
id=in.raghav.sill.updatetest
port=48214
tmp=${$(mktemp -d):A}; where=${WHERE:-$tmp}
temp_items=${TMPDIR%/}/TemporaryItems
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
running() { for p in $(pgrep -x Sill); do [[ $(ps -o comm= -p $p) == "$where/SillTest-$1.app/Contents/MacOS/Sill" ]] && echo $p; done }
cleanup() {
  for n in $all; do security delete-generic-password -s "in.raghav.sill.clipboard $tmp/data-$n" > /dev/null 2>&1; for p in $(running $n); do kill -9 $p; done; $register -u $where/SillTest-$n.app 2>/dev/null; rm -rf $where/SillTest-$n.app; done
  kill $server 2>/dev/null
  defaults delete $id 2>/dev/null
  rm -rf $tmp ~/Library/Preferences/$id.plist ~/Library/Caches/$id ~/Library/HTTPStorages/$id
}
all=(good asks crash hang torn forged impostor quit)
trap cleanup EXIT
trap 'exit 130' INT TERM HUP PIPE
result=0
check() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got “$2”, not “$3”"; result=1; fi }

# Two signers. The apps trust the first.
xcrun swiftc -suppress-warnings scripts/sign.swift -o $tmp/sign || exit 1
print '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=Sill update test\n[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning' > $tmp/conf
for who in maker stranger; do
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 2 -config $tmp/conf -keyout $tmp/$who.key -out $tmp/$who.cert 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey $tmp/$who.key -in $tmp/$who.cert -passout pass:sill | base64 > $tmp/$who.p12
  $tmp/sign new > $tmp/$who.pair
done
print_of() { /usr/bin/openssl x509 -in $tmp/$1.cert -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':' }

# app <folder> <version> <signer> [a program to put in place of Sill's]
app() {
  mkdir -p $1; ditto build/dd/Build/Products/Debug/Sill.app $1/Sill.app
  local plist=$1/Sill.app/Contents/Info.plist
  /usr/libexec/PlistBuddy -c "Set CFBundleIdentifier $id" -c "Set CFBundleShortVersionString $2" -c "Add NSAppTransportSecurity dict" -c "Add NSAppTransportSecurity:NSAllowsLocalNetworking bool true" $plist
  if [[ -n $4 ]]; then rm -rf $1/Sill.app/Contents/MacOS/*; print $4 | xcrun clang -x c - -o $1/Sill.app/Contents/MacOS/Sill; fi
  $tmp/sign app $1/Sill.app < $tmp/$3.p12 || exit 1
}
# offer <name> <signer of the feed>
offer() {
  ditto -c -k --keepParent $tmp/new-$1/Sill.app $tmp/web/$1/Sill.zip
  print -- '- **Something** new' > $tmp/notes
  sed -n 1p $tmp/$2.pair | $tmp/sign feed $tmp/web/$1/Sill.zip 9.0 26.0 http://127.0.0.1:$port/$1/Sill.zip $tmp/notes $tmp/web/$1/update.json || exit 1
}
mkdir -p $tmp/web/{good,asks,crash,hang,torn,forged,impostor,quit} $tmp/data-{good,asks,crash}
touch $tmp/data-{good,crash}/test-clip
app $tmp/old 1.0 maker
app $tmp/new-good 9.0 maker
app $tmp/new-crash 9.0 maker 'int main(void) { return 1; }'
app $tmp/new-hang 9.0 maker '#include <unistd.h>
int main(void) { for (;;) pause(); }'
app $tmp/new-impostor 9.0 stranger
for n in asks torn forged quit; do ln -s new-good $tmp/new-$n; done
for n in good asks crash hang torn impostor quit; do offer $n maker; done
offer forged stranger
printf x | dd of=$tmp/web/torn/Sill.zip bs=1 seek=5000 conv=notrunc 2>/dev/null
(cd $tmp/web && exec python3 -m http.server $port --bind 127.0.0.1 > /dev/null 2>&1) & server=$!

# begin <name> [now|hold]: starts version 1.0 with every part of Sill off, looking at its own feed.
begin() {
  mkdir -p $tmp/data-$1/settings; [[ -f $tmp/data-$1/settings/enabled.json ]] || print -n '[]' > $tmp/data-$1/settings/enabled.json
  [[ -d $where/SillTest-$1.app ]] || ditto $tmp/old/Sill.app $where/SillTest-$1.app
  SILL_FOLDER=$tmp/data-$1 SILL_FEED=http://127.0.0.1:$port/$1/update.json SILL_FEED_KEY=$(sed -n 2p $tmp/maker.pair) SILL_UPDATE_NOW=${2:-now} \
    SILL_FEED_SIGNER="identifier \"$id\" and certificate leaf = H\"$(print_of maker)\"" $where/SillTest-$1.app/Contents/MacOS/Sill --quiet > $tmp/$1.log 2>&1 &!
}
version() { /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' $where/SillTest-$1.app/Contents/Info.plist 2>/dev/null }
there() { (cd $tmp/data-$1 && print -l *(N) | grep -E 'updating|previous|refused' | tr '\n' ' ') }
until_() { local end=$((SECONDS + $1)); shift; while (( SECONDS < end )); do eval "$@" && return 0; sleep 0.3; done; return 1 }
staged() { find $temp_items -maxdepth 2 -path '*NSIRD_*' -name Sill.app 2>/dev/null | wc -l | tr -d ' ' }
before=$(staged)
began=$SECONDS
for n in $all; do begin $n $([[ $n == quit ]] && echo hold); done
until_ 10 "grep -q downloading $tmp/asks.log"; : > $tmp/data-asks/test-wait

for pair in "torn|didn’t arrive in one piece" "forged|isn’t signed by Sill’s maker" "impostor|isn’t a genuine copy"; do
  n=${pair%%|*}; until_ 15 "grep -q failed $tmp/$n.log"
  check "$n: refused, and says why" "$(grep -c "${pair#*|}" $tmp/$n.log)" 1
  check "$n: still running the version it had" "$(version $n) $(running $n | wc -l | tr -d ' ')" "1.0 1"
done
until_ 15 "grep -q ready $tmp/quit.log"
kill $(running quit); until_ 5 '[[ -z $(running quit) ]]'
check "quit: an update that's waiting isn't put in as Sill quits" "$(version quit) $(there quit)$(ls $tmp/data-quit | grep -c update-checked)" "1.0 0"

old=$(codesign -d -r- $tmp/old/Sill.app 2>/dev/null)
until_ 20 '[[ $(version good) == 9.0 && -z $(there good) ]]'
check "good: updated, running, and tidied up in $((SECONDS - began)) s" "$(version good) $(running good | wc -l | tr -d ' ') $(there good)" "9.0 1 "
check "good: macOS takes it for the same app" "$(codesign -d -r- $where/SillTest-good.app 2>/dev/null)" "$old"
check "good: settings are still there" "$(cat $tmp/data-good/settings/enabled.json)" "[]"

until_ 12 '[[ ! -e $tmp/data-good/clipboard/handover ]]'
check "good: the new version can read the old one's clipboard history, and nobody is asked" "$(tr '\n' ' ' < $tmp/data-good/test-clip.log)$(ls $tmp/data-good/clipboard | tr '\n' ' ')" "1.0 reads [] 9.0 reads [from 1.0] history "

for n in crash hang; do
  until_ 50 '[[ $(version $n) == 1.0 && -f $tmp/data-$n/refused-update && ! -e $tmp/data-$n/updating.json && -n $(running $n) ]]'
  check "$n: the old version is back and running after $((SECONDS - began)) s" "$(version $n) $(running $n | wc -l | tr -d ' ') $(there $n)$(cat $tmp/data-$n/refused-update 2>/dev/null)" "1.0 1 refused-update 9.0"
done
until_ 12 '[[ ! -e $tmp/data-crash/clipboard/handover && $(wc -l < $tmp/data-crash/test-clip.log) -ge 2 ]]'
check "crash: the old version can still read its own" "$(tr '\n' ' ' < $tmp/data-crash/test-clip.log)$(ls $tmp/data-crash/clipboard | tr '\n' ' ')" "1.0 reads [] 1.0 reads [from 1.0] history "
check "asks: a version that waits for the user is left alone" "$(version asks) $(running asks | wc -l | tr -d ' ') $(there asks)" "9.0 1 "
kill $(running crash); until_ 5 '[[ -z $(running crash) ]]'; rm -f $tmp/data-crash/update-checked.json; begin crash; until_ 10 "grep -q failed $tmp/crash.log"
check "crash: it says so, and doesn't try that version again by itself" "$(grep -c "9.0 didn’t start on this Mac" $tmp/crash.log) $(grep -c ready $tmp/crash.log)" "1 0"
check "nothing left in the temporary folder" "$(staged)" "$before"
[[ $result == 0 ]] && echo PASS || { echo FAILED; tail -n 5 $tmp/*.log; }
exit $result
