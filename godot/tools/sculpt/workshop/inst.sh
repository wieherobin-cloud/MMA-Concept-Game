# packs the assembled fighters into the project and imports them
cd /c/Users/robin/MMA-Concept-Game/godot
(for w in ${*:-striker wrestler bjj}; do timeout 60 $G --headless --path . --script res://tools/sculpt/pack.gd -- $S/sc/out/game $w > $S/pack_$w.txt 2>&1 & done; wait)
grep -h "PACKED\|rror" $S/pack_*.txt
timeout 90 $G --headless --path . --import > $S/imp.txt 2>&1; grep -i "error" $S/imp.txt | head -5
