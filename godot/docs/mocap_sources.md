# Motion capture and animation sources for the MMA game

Researched December 2026 from the official pages listed below. This is a licence summary, not legal advice. Where a page could not be reached or did not say something, the table says so. Re-check the licence page before you buy or import anything, because vendors change their terms.

## What the project needs

- **Rig:** Quaternius Universal Base Characters. These use 65 bones with UE5 mannequin names (`pelvis`, `spine_01..`, `clavicle_l`, `upperarm_l`, `thigh_l`, `calf_l`, `ball_l`, `neck_01`, `head`, ...).
- **Missing clips:** fighting-stance idle, stance footwork and strafing, kicks (leg, body, head), hooks and uppercuts, blocks, varied hit reactions, stagger and stumble, knockdowns and KO falls, get-ups from the mat, clinch and grappling, takedowns.
- **The licence question that matters most:** the repo is public and open source. Anything committed to it, including Godot `.res`, `.tres` or `.anim` files converted from a source, counts as redistributing the raw animation data in an editable form. "Royalty-free for use in your game" is **not** the same as "may be published in a public repo".

## Ranked table

The ranking puts licence fit first, then fighting coverage, then retargeting effort.

| Rank | Source | Commercial use | Raw files in a public OSS repo | Attribution | AI-training clause | Price | Format / skeleton | Retarget effort to UE5 names | Fighting coverage |
|---|---|---|---|---|---|---|---|---|---|
| 1 | **Quaternius UAL2** | Yes (CC0) | **Yes** (CC0) | None | None | Standard: pay what you want, $0 possible (about 42 clips). Source: $14.99+ (110+ clips plus .blend) | FBX, GLB, Blend. Same rig family as UAL1 and the UBC characters | **None** (same bone names) | Low. The free list has `MELEE_HOOK`, `MELEE_HOOK_REC`, `KNOCKBACK`, `LAYFACEUP`, `IDLE_SHIELD` and sword combos. No kicks, blocks or get-ups are named. The Source tier list is only in an image, so check the anim viewer before buying |
| 2 | **CMU Graphics Lab Mocap DB** | Yes: "free for use in research and commercial projects" (READMEFIRST in the BVH conversion) | **Probably yes** for free, non-resale redistribution. Raw data is widely mirrored on GitHub. The official FAQ is reported to forbid *reselling* the data, but the CMU server timed out, so I could not verify this | Requested: "The data used in this project was obtained from mocap.cs.cmu.edu." | None | Free | BVH (31-joint) or ASF/AMC. A 4TU FBX conversion is **CC BY-NC**, so avoid that copy | **High.** Needs a Blender import, retarget and cleanup. Old data with noisy feet and hands | Medium-low. Some boxing, martial-arts kicks, falls and roll-overs, but amateur performers and little game-ready looping |
| 3 | **100STYLE** (Ian Mason) | Yes (CC BY 4.0) | **Yes**, with credit | Required: "The 100STYLE Dataset - Ian Mason" | None | Free | BVH, 28-bone XSens skeleton. A retargeted FBX/BVH version exists from Daniel Holden | High (BVH retarget) | Locomotion only (100 walk, run, sidestep and idle styles). At most useful as raw material for stance footwork, with no strikes |
| 4 | **OpenGameArt / itch.io CC0 or CC-BY** | Per asset | Yes if CC0 or CC-BY | Per asset | Per asset | Free | Mostly 2D sprites. Very few rigged 3D humanoid fight sets. The "ActionArmy dummy" (has KO, fall and get-up) shows no clear licence | Varies | Very low for 3D |
| 5 | **Mixamo** (Adobe) | Yes, royalty-free in your projects (community FAQ; Adobe's FAQ page returned 403) | **No.** Adobe-community consensus and Adobe staff answers say raw or edited Mixamo files must not be redistributed, and a public GitHub repo was specifically called out as not allowed | None | Adobe general ToU. No Mixamo-specific clause found | Free (Adobe ID) | FBX/DAE. Mixamo skeleton (`mixamorig:Hips`...), T-pose, 52-65 bones | Medium. Godot's BoneMap with SkeletonProfileHumanoid handles it, but you need to fix the rest pose (T-pose vs A-pose), finger naming and in-place vs root motion | **Highest free coverage:** boxing and MMA idles, jabs, hooks, uppercuts, many kicks, blocks, head and body hit reactions, stunned, knocked out, getting up, some takedown and grapple clips. Names are from general knowledge, so verify them on mixamo.com |
| 6 | **Fab paid packs** (third-party sellers): e.g. "Knockdown & Get-Up Animation Pack" (Raise Creation, about 10 EUR, 50+ clips, FBX, "allows usage with AI: yes") and "Kickbox Animation Pack" (Neklan, about 31 EUR, 218 clips incl. kicks, hit reactions and knockouts, FBX) | Yes (Fab Standard) | **No.** Fab Standard forbids distributing content "on a standalone basis" except to collaborators. A private repo is OK, a public one is not | No | Per listing ("Allows usage with AI" flag). The Fab summary has no general clause | About 10-31 EUR each | FBX, usually UE4 or UE5 mannequin. Confirm the skeleton on each listing | **Low** if it is the UE5 mannequin. Low-medium if UE4 (fewer spine bones) | High. Together these two cover most of the list except clinch and takedowns |
| 7 | **Fab / legacy Marketplace free:** "Frank Climax's Fighting Set" (217 motions incl. hits, KO, grapples; free; vault-only, not migrated to Fab) | Likely yes (Standard). Listing page returned 403, so I could not confirm the licence | **No** (same standalone-redistribution rule) | No | Unknown | Free if already in a vault | UE asset (export FBX from UE) | Low-medium | High (fighting-game style, incl. grapples) |
| 8 | **Paragon assets** (Epic) | Yes | **No** | No | n/a | Free | UE assets | Medium (Paragon skeletons differ from the mannequin) | Hero-specific melee, little MMA. Older listings were "UE-Only"; the label may be gone on Fab but Epic has not confirmed this. **Avoid** |
| 9 | **GameDev Hero** (itch.io / Fab): Unarmed Fighting Animation V2/V4 | Yes (itch licence link). Terms not summarised on the page | Not stated. Assume no | Not stated | Not stated | About $22-25 | FBX "based on the UE5 mannequin", plus Mixamo and Unity versions | Low | Medium: 40 attacks, 40 reactions, dash, dodge, roll, death, 2 rises. No kicks or blocks are listed |
| 10 | **Rokoko** (263 free assets plus a $3-6/clip Motion Library) | Yes, incl. commercial | **No.** ToS 5.3 says "may not reproduce, distribute, sublicense..." except as integrated in productions. The licence is also tied to the period you hold an account | No | **AI/ML training prohibited** without written approval (5.4) | Free / $3-6 per clip | FBX/BVH, Rokoko body | Medium | Unknown for the free set; some third-party fight clips in the Motion Library |
| 11 | **MoCap Online** (e.g. Punch pack $2.99, Boxing Pro, free starter packs) | Yes under the Standard licence, capped at 1M end users / $1M revenue. Work-for-hire needs a Commercial licence | **No:** "Distribution is allowed only as binary-only" | No | **Any AI use needs written permission** (AI Usage Permit) | $3 to $100+ | FBX, UE, Unity, BIP, Blender, iClone | Low-medium (UE versions on mannequin) | High for striking (boxing, punch, kick packs) |
| 12 | **Unity Asset Store** packs (Kevin Iglesias Human Melee, Fighting Animset Pro $80, Punch Perfect boxing, Frank Fighting Pack $39.99) | Yes. Unity says other engines are allowed under the standard EULA | **No:** distribution only "as incorporated and embedded" in a product | No | **AI/ML training prohibited** without consent (Terms 3.8(v), EULA 2.2.1.1(g)) | $5-80 | FBX (Unity Humanoid) | Medium | Kevin Iglesias packs are weapon melee, not unarmed MMA. Fighting Animset Pro and Punch Perfect are relevant |
| 13 | **Truebones** | "Royalty free ... any and all purposes even commercial" (2019 terms) | Unclear, so treat as no | Unclear | Unclear | The free code has ended. Mega bundle about $45 | FBX/BVH, various rigs | Medium-high | Large, mixed-quality library |
| 14 | **ActorCore / Reallusion** | Only when "fully integrated, compiled, or packaged" | **No**, and end users must not be able to extract skeletal components | No | **Prohibited** under the Standard licence; Enterprise licence needed | Paid per pack (e.g. Martial Arts Boxing about $39) | FBX via iClone. Export outside Reallusion software "is restricted" | Medium | High (boxing, martial arts, hand-to-hand). **Avoid:** the most restrictive terms of the lot |
| 15 | **Bandai Namco Research Motion dataset** | **No** (CC BY-NC 4.0) | Yes, but non-commercial only | Yes | n/a | Free | BVH | High | Dataset 1 includes "fighting" content in 15 styles. **Avoid** unless the game stays non-commercial forever |
| 16 | **LAFAN1** (Ubisoft) | **No** (CC BY-NC-ND 4.0) | No derivatives, so retargeted files cannot be shared | Yes | n/a | Free | BVH (also c3d/fbx folders) | High | Fight (3 takes), push and stumble, fall and get-up (6 takes). Great data, wrong licence. **Avoid** |
| 17 | **AMASS** | **No.** Non-commercial research only; commercial licence on request | **No** (single user, no sharing) | Citation | Commercial model training prohibited | Free (registration) | SMPL parameters | Very high | Includes CMU and others. **Avoid** |
| 18 | **Move.ai** | n/a | n/a | n/a | n/a | n/a | n/a | n/a | No free public animation library found. Move.ai is a capture service (API/EULA only), so it is only relevant if you capture your own moves |

## Notes

- **Retargeting cost.** Packs already on the UE5 mannequin need almost no work, because the Quaternius UBC rig uses the same names. Still compare the rest pose and spine count (UE4 has `spine_01..03`, UE5 has `spine_01..05`). Mixamo needs a Godot `BoneMap` with `SkeletonProfileHumanoid`, or a Blender retarget, plus rest-pose correction. BVH datasets (CMU, 100STYLE, LAFAN1, Bandai) need a Blender import, a retarget onto the UBC armature (e.g. the Rokoko Blender add-on or Auto-Rig Pro), and foot-contact cleanup.
- **"Baked into the game" vs. "in the repo".** Mixamo, Fab, Unity, Rokoko, MoCap Online and Reallusion all allow use inside a shipped game but forbid publishing the raw files. For a public open-source repo this means:
  - keep such assets in a git-ignored folder, e.g. `godot/assets_thirdparty/`, or in a separate private repo;
  - document how each contributor gets them;
  - ship them only inside exported builds (`.pck`).
  Converted Godot animation resources committed to the public repo would still be redistribution.
- **AI clauses.** Unity, Rokoko, Reallusion and MoCap Online all ban AI/ML training or use without permission. This only matters if the project later trains a motion model. The CC0, CC-BY and CMU sources have no such clause.
- **Mixamo's terms are hard to cite.** Adobe no longer publishes a separate Mixamo licence and its FAQ blocked the fetch. The "no raw redistribution" rule comes from Adobe Community answers that have been repeated consistently for years.

## Recommendation

1. **Allowed in the public repo:** only CC0, CC-BY and CMU data.
   - Get **Quaternius UAL2 Standard** (free). Consider the **Source** tier ($14.99) only after checking the anim viewer for hook, knockback and lay-down clips; expect few fighting clips.
   - Use **CMU** BVH clips for falls, rolls, boxing and kicks where the quality is acceptable, credit them as requested, and avoid the CC BY-NC FBX conversion.
   - Optionally use **100STYLE** (credit required) as a base for stance footwork.
   - Combine these with the existing procedural animation.
2. **Best fighting coverage per euro, kept out of the public repo:**
   - The **Fab "Knockdown & Get-Up Animation Pack"** (about 10 EUR) plus the **"Kickbox Animation Pack"** (about 31 EUR) cover stance, strikes, kicks, hit reactions, knockdowns and get-ups. Confirm each listing's skeleton (prefer UE5 mannequin) and licence tier before buying.
   - **Mixamo** is the free alternative with the widest coverage, including clinch and takedown-like clips, under the same no-redistribution rule.
   - Put either in a git-ignored folder and ship it only in builds.
3. **Clinch, grappling and takedowns** are the gap no free, redistributable source fills well. Options:
   - Frank Climax's fighting set (grapples) if it is already in an Epic vault;
   - Mixamo's few grapple and takedown clips;
   - hand-keying in Blender;
   - capturing your own moves (phone mocap such as Move.ai or Rokoko Vision; you own the result, subject to that service's terms).
4. **Avoid:**
   - LAFAN1, Bandai Namco and AMASS (non-commercial; LAFAN1 also no-derivatives);
   - ActorCore/Reallusion (export restrictions, AI ban, enterprise upsell);
   - Paragon (possible UE-only label, not MMA content);
   - the CC BY-NC CMU FBX conversion on 4TU;
   - any Truebones or itch pack whose licence page does not explicitly answer the redistribution question.

## Sources

- Quaternius UAL2: https://quaternius.com/packs/universalanimationlibrary2.html and https://quaternius.itch.io/universal-animation-library-2
- CMU usage text (BVH conversion README): https://raw.githubusercontent.com/meshula/cmu-mocap/master/READMEFIRST.txt (mocap.cs.cmu.edu timed out)
- 100STYLE: https://www.ianxmason.com/100style/
- LAFAN1: https://github.com/ubisoft/ubisoft-laforge-animation-dataset
- Bandai Namco: https://github.com/BandaiNamcoResearchInc/Bandai-Namco-Research-Motiondataset
- AMASS licence: https://amass.is.tue.mpg.de/license.html
- Fab licence summary: https://www.fab.com/eula and https://www.fab.com/cla
- Fab packs: https://www.fab.com/listings/17ffa308-76fe-4b5a-918e-32012ad8a580 and https://fab.com/s/507952415028
- Unity Asset Store terms: https://unity.com/legal/as-terms and https://support.unity.com/hc/en-us/articles/34387186019988
- Rokoko: https://www.rokoko.com/studio-term-of-use and https://www.rokoko.com/mocap/free-mocap-assets
- MoCap Online: https://mocaponline.com/pages/license
- Reallusion EULA: https://www.reallusion.com/Content/EULA/EULA.htm
- GameDev Hero: https://gamedev-hero.itch.io/unarmed-fighting-animation-v2
- Kevin Iglesias: https://kevdev.itch.io
- Mixamo redistribution discussion: https://community.adobe.com/questions-617/creation-of-an-open-source-game-repository-with-mixamo-animations-568796
- Fab and GitHub discussion: https://forums.unrealengine.com/t/github-project-distribution-and-free-fab-assets/2665655
