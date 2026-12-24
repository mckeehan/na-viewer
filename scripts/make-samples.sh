#!/bin/sh
# Makes two sample todo files to learn from, with dates around today. See docs/samples.md.
#
#   scripts/make-samples.sh [folder] [extension]
#
# The folder is ~/na-samples and the extension taskpaper, na's own, unless you choose others.
set -eu
FOLDER="${1:-$HOME/na-samples}"
EXT="${2:-taskpaper}"
EXT="${EXT#.}"

if [ -e "$FOLDER" ]; then
  echo "$FOLDER already exists. Delete it first, or choose another folder." >&2
  exit 1
fi
mkdir -p "$FOLDER"

# day 3 is three days from now, day -2 the day before yesterday.
day() { date -v"$([ "$1" -lt 0 ] && echo "$1" || echo "+$1")"d +%Y-%m-%d; }

cat > "$FOLDER/Home.$EXT" <<FILE
Inbox:
	- Ask Robin about the spare key @na @phone
House:
	- Replace the smoke detector battery @na @home @due($(day -2))
	- Pay the water bill @na @desk @due($(day 0) 17:00) @repeat(every month)
		The account number is in the blue folder.
	- Change the furnace filter @home @defer($(day 20)) @repeat(every 3 months after completion)
	- Book the chimney sweep @phone @due($(day 12))
	Garden:
		- Order seeds for spring @na @errand @flagged
			Tomatoes, basil and something tall for the back fence.
			https://example.com/seeds
		- Prune the apple tree @home @defer($(day 40))
		- Clean and oil the tools @home
Trip to the Coast: @projecttype(sequential)
	- Compare train times @na @desk
	- Reserve the cottage @desk @priority(4)
	- Pack @home
		- Find the big suitcase
		- Print the tickets
Learn to Bake Bread:
	- Buy a proofing basket @na @errand
	- Try the simple recipe @home
Archive:
	- Fix the gate latch @done($(day -3) 16:20)
Errands @search(@errand and not @done)
Project Reviews:
	House @review(every 2 weeks) @reviewed($(day -3))
	Learn to Bake Bread @onhold
FILE

cat > "$FOLDER/Work.$EXT" <<FILE
Inbox:
Newsletter: @projecttype(sequential)
	- Draft the next issue @na @desk @due($(day 1))
	- Choose a cover photo @desk @today
	- Send it to the printer @waiting(proofs)
Website: @projecttype(parallel)
	- Fix the broken contact form @na @desk @flagged @priority(5)
	- Write alt text for the gallery @desk
	- Try a darker color scheme @maybe
Office Move:
	- Measure the new room @na @errand
	- Order boxes @desk
Tidy the Shared Folder:
	- Delete old drafts @desk
	- Agree on names for new files @desk
Archive:
	- Renew the web address @done($(day -8) 10:05)
Project Reviews:
	Office Move @deferuntil($(day 30))
FILE

echo "Made Home.$EXT and Work.$EXT in $FOLDER"
