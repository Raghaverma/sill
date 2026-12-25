#!/bin/zsh
# The two keys that prove an update really comes from Sill's maker. They live in the login keychain.
#   scripts/keys.sh make            makes them. Only ever needed once: copies already out there only trust the first pair
#   scripts/keys.sh backup <file>   saves both, locked with a password you choose
#   scripts/keys.sh restore <file>  brings them back on another Mac
set -e
cd "${0:A:h}/.."
name="Sill release keys"
read_key() { security find-generic-password -s "$name" -a "$1" -w 2>/dev/null }
# Through standard input, so a key never shows up in the list of running commands.
save_key() { print -r -- "add-generic-password -s \"$name\" -a \"$1\" -T /usr/bin/security -w \"$2\"" | security -i > /dev/null; [[ $(read_key $1) == "$2" ]] || { echo "The keychain didn't keep the key called $1."; exit 1; } }
case $1 in
make)
  read_key updates > /dev/null && { echo "There are keys already. New ones would cut off every copy of Sill that's out there."; exit 1; }
  mkdir -p build; xcrun swiftc -suppress-warnings scripts/sign.swift -o build/sign
  tmp=$(mktemp -d); chmod 700 $tmp; trap 'rm -rf $tmp' EXIT
  print '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=Sill\n[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning' > $tmp/conf
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 10950 -config $tmp/conf -keyout $tmp/key -out $tmp/cert 2>/dev/null
  save_key app "$(/usr/bin/openssl pkcs12 -export -inkey $tmp/key -in $tmp/cert -passout pass:sill -name Sill | base64 | tr -d '\n')"
  pair=("${(@f)$(build/sign new)}")
  save_key updates $pair[1]
  echo "Made. These public halves go into Sources/Core/Updater.swift:"
  echo "certificate $(/usr/bin/openssl x509 -in $tmp/cert -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')"
  echo "public key  $pair[2]"
  echo "Now make a backup: scripts/keys.sh backup <file>"
  ;;
backup)
  [[ -n $2 ]] || { echo "Say where to save it."; exit 1; }
  app=$(read_key app) updates=$(read_key updates) || { echo "There are no keys on this Mac."; exit 1; }
  print -r -- "$app $updates" | /usr/bin/openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -a -out "$2" && chmod 600 "$2" && echo "Saved to $2. Keep it somewhere safe that isn't this Mac."
  ;;
restore)
  both=(${(s: :)$(/usr/bin/openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -a -in "$2")})
  [[ ${#both} == 2 ]] || { echo "That didn't open."; exit 1; }
  save_key app $both[1]; save_key updates $both[2]; echo "Both keys are in your keychain."
  ;;
*) sed -n '2,5p' "$0" ;;
esac
