# Bestiary design (M21: 33 -> 83 creatures)

Owner request (2026-12-29): at least 80 creatures, each properly designed.
Read `docs/GUILDS.md` first: the guild briefs decide every guild creature's look
(shape rule, materials, **Avoid**). Rules for every entry:

- **Original names and designs.** A creature may be the same *kind of animal* a
  card shows (a dinosaur, an elk, a goblin) - nobody owns those - but never a copy
  of one card's specific design, name or art.
- **Reads as:** the animal a player should recognise at 30 m, from the silhouette
  alone. That goes into `shape._reads` in `data/creatures.json`.
- **One signature feature** that ties it to its home (the guild's shape rule, or
  the rift's cracked glass). Everything else stays simple.
- **Creature types are never restricted** (owner rule): zombies, ghouls, goblins, dragons, demons, elves, merfolk... any type may live anywhere, guilds included. The Wilds and the Glassfallen are homes for variety, not a fence.

**Homes.** Guild creatures spawn in their district (`guilds.json` creature list).
**Wilds** roam every district at a low rate. **Glassfallen** came down with the sky
on the Night of Falling Glass: they spawn at night, near rift portals and in the
Undercroft, and their bodies carry cracked, faintly lit glass.

Columns: id · name · reads as · signature (silhouette) · colours · behaviour ·
favourite food · field note (bestiary flavour, written fresh).

---

## Azure Concord (plumb line: straight verticals, hanging weights)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| plumb_ox | Plumbline Ox | tall ox | a long straight dewlap that hangs like a plumb line; brass nose weight | slate grey, white blaze, brass | docile, rideable hauler | berries | "Surveyors trust its dewlap over their own levels." |
| stilt_owl | Stilt Owl | long-legged owl | stands on one leg, perfectly vertical, for hours | ash white, blue-grey bars | skittish flyer, hunts moths | raw_meat | "It has never once been seen to lean." |
| marble_newt | Marble Newt | salamander | white skin with fine grey veins, like court stone | white, grey veins, pale blue gills | passive, lives in court pools | berries | "Clerks polish the court steps around it rather than move it." |

## Thornwild Pact (closing jaw: two curves that almost meet)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| jawback_croc | Jawback | crocodile | back plates that close over it like a second jaw when it sleeps | moss green, bone plates | ambush carnivore near water | raw_meat | "If its back is open, it is awake." |
| scarline_boar | Scarline Boar | boar | short curved tusks that nearly meet; one long pale scar each side | russet, cream scars | territorial, charges | berries | "Pact children are given the scar the boar has." |
| thorn_raptor | Thorn Raptor | raptor dinosaur | sickle claws that curve toward each other; small crest | rust red, dark stripes | pack hunter, fast | raw_meat | "It hunts in pairs and keeps the promise of the pair." |

## Skyforge Collective (counterweight: a load hung against a load)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| gantry_sloth | Gantry Sloth | long-armed sloth / ape | very long arms; heavy round club at the tail tip, carried as a counterweight | soot grey, iron club | passive, slow, strong | berries | "Riggers time their lifts by its swing." |
| hook_goat | Hookhorn Goat | mountain goat | horns that curl into hooks; climbs scaffolds | dun, black legs | skittish, rideable | berries | "It will hang from a beam by its horns to sleep." |
| kite_lizard | Kite Lizard | gliding lizard | rib membranes it spreads to glide on furnace updrafts | copper, cyan membrane | passive flyer | raw_meat | "Plated in what it eats; it eats rivets." |

## Rotbloom Circle (gill: layered fins and frills)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| gill_otter | Gill Otter | otter | a ruff of pink gill fronds behind the head | wet brown, pink gills | playful, passive | raw_meat | "It brings the gardeners stones. Nobody knows why." |
| loam_roller | Loam Roller | dung beetle | pushes a seed ball bigger than itself | black-green shell | passive insect | berries | "Every ball it rolls sprouts in spring." |
| bloomshroom | Bloomshroom | walking mushroom (plant monster) | a wide gilled cap on two root legs | cream gills, plum cap | timid; puffs sleep spores when hit | mushroom | "It walks to where it will be needed and waits." |

## Gilded Tally (knot: cords, knots, wax, honeycomb)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| wax_bee | Waxwarden Bee | giant bee | fat honeycomb-patterned abdomen; carries wax on its legs | honey gold, black bands | territorial when its hive is near | berries | "A Tally contract is sealed in its wax." |
| knot_python | Knotted Python | python | sleeps tied in a knot; knot patterns along its back | cream, brown knot marks | ambush carnivore | raw_meat | "Untie it and it will retie itself, the same knot." |
| tally_badger | Counting Badger | badger | a stripe that stops in a knot; hoards things in rows | grey, black-white stripe | territorial, digs | berries | "It counts its hoard every dusk and is never short." |

## Cinderhorde (bell mouth: flared openings, throats, horns)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| choir_wolf | Choir Wolf | wolf | flared muzzle; packs howl in chords | ash grey, ember throat | pack, aggressive at night | raw_meat | "Each pack sings one chord. Two packs never share one." |
| kiln_newt | Kiln Salamander | salamander | glowing cracks along the back, cooling to black glass | black glass, orange cracks | passive, warm to sleep beside | raw_meat | "The choir keeps one in every drum to keep the skin taut." |
| bellthroat_vulture | Bellthroat Vulture | vulture | a red throat sac it inflates to boom | black, red sac, bare pink head | scavenger flyer | raw_meat | "Its boom is the first note of every song." |

## Stormroot Assembly (fork: one line that splits in two)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| forkhorn_elk | Forkhorn Elk | elk | huge antlers that fork twice, wide and flat | chestnut, cream rump, copper-tipped antlers | territorial, rideable | berries | "Voters touch its antler before a vote; it does not mind." |
| rodtail_monitor | Rodtail Monitor | monitor lizard | a tail that splits into two tips | slate blue, white bands | territorial | raw_meat | "Lightning finds the fork of its tail, and it lets it." |
| vote_crow | Votecrow | crow | gathers only in odd-numbered flocks | blue-black, white eye ring | passive flyer | berries | "Count them. It is always odd." |

## Veilmind Syndicate (missing piece: one part absent)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| halfmask_fox | Halfmask Fox | fox | a dark patch over exactly half its face; one ear | warm red, black half-face | skittish thief | berries | "Traders leave the left half of a meal out for it." |
| gapshell_snail | Gapshell Snail | giant snail | a shell with one clean piece missing | lilac shell, grey body | passive, slow | mushroom | "Look through the gap and you see what it remembers." |
| market_cat | Market Cat | long cat | very long body, tail missing its tip | tabby amber | passive, follows traders | raw_meat | "No one owns it; every stall feeds it." |

## Verdant Wardens (sheltering arch: arches, overhangs, cloaks)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| shelter_bear | Shelter Bear | bear | a high arched back; cubs walk under it | honey brown, cream muzzle | territorial with young, rideable | berries | "Shepherds sleep under it in storms." |
| archroot | Archroot | treant (plant monster) | a walking tree whose two trunks arch into one crown | bark brown, moss, leaf crown | passive giant; furious if cut | berries | "It stands over a sleeping herd until the frost is gone." |
| bell_hare | Bell Hare | hare | long ears that flare like bells at the tips | sand, white belly | skittish | berries | "When the hares go quiet, the shepherds count the flock." |

## Quickgene Laboratory (egg: rounded, smooth, cradled)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| brood_moa | Brood Moa | giant flightless bird | an egg-round body on long legs; tiny wings | speckled cream, teal neck | passive, rideable | berries | "It sits on any egg it finds, even stones." |
| quilt_pangolin | Quilt Pangolin | pangolin | scales sewn in quilted rows; curls into a ball | soft teal, pale seams | passive, curls when hit | berries | "The nurses stitched their coats after its scales." |
| yolkling | Yolkling | slime | an egg-shaped gel with a bright yolk inside | clear amber, yolk gold | passive, bounces | berries | "It is happiest in a warm hand." |

---

## The Wilds (roam every district, low rate)

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| greycoat_wolf | Greycoat Wolf | wolf | lean, long legs, bushy tail, ears up | grey, cream belly | pack, aggressive at night | raw_meat | "They follow the herds between districts and belong to none." |
| ridge_bear | Ridge Bear | bear | big shoulder hump, short tail | dark brown, grizzled back | territorial, rideable | berries | "It owns whatever ridge it is standing on." |
| highland_elk | Highland Elk | elk | tall, heavy neck mane, wide antlers | brown, darker neck | skittish herd, rideable | berries | "The oldest bulls remember the roads before the districts." |
| bristle_boar | Bristle Boar | wild boar | bristle ridge, upturned tusks | black-brown | territorial, charges | berries | "Ugly, fast, and delicious." |
| dire_lynx | Dire Lynx | lynx | tufted ears, short tail, big paws | tawny, black spots | ambush hunter | raw_meat | "You see the ear tufts last." |
| snatchkin | Snatchkin | goblin (small wild folk) | big ears, long nose, oversized sack on the back | green-grey, patched brown sack | skittish thief in groups; flee, then return | berries | "They take what is dropped. Nobody has ever seen them drop anything." |
| boulder_troll | Boulder Troll | troll | stone-plated shoulders, long arms, small head | grey-green, lichen spots | territorial, slow, hits hard | raw_meat | "It sleeps as a rock. The moss gives it away." |
| hill_wyvern | Hill Wyvern | wyvern (two-legged dragon) | wings that double as front legs, long tail | sandstone, rust wings | aggressive flyer, rare | raw_meat | "It nests on the ruins of the old roads." |
| heath_drake | Heath Drake | dragon (four legs + wings) | four legs, broad wings, horned head | heather purple, gold belly | territorial, very rare, rideable flyer | raw_meat | "Older than the Accord, and unimpressed by it." |
| thornback_hog | Thornback Hedgehog | giant hedgehog | dome of spines, small snout | brown spines, cream face | passive, curls when hit | berries | "Pick it up exactly once." |

## The Glassfallen (came down with the sky; night, rifts, Undercroft)

Shared signature: cracked, faintly glowing glass somewhere on the body, and a slow
drift, as if they don't quite weigh what they look like.

| id | Name | Reads as | Signature | Colours | Behaviour | Food | Field note |
|---|---|---|---|---|---|---|---|
| shard_golem | Shard Golem | earth / glass elemental | a body of floating glass shards around a dim core | smoky glass, blue core | territorial, slow, heavy | aether_shard | "It is trying to put itself back into the shape of the sky." |
| cinderling | Cinderling | fire elemental | a small flame body with a glass face | orange, white core | aggressive at night | aether_shard | "It cries glass when it sleeps." |
| rainwalker | Rainwalker | water elemental | a tall column of falling rain in a body shape | grey-blue, white foam | passive in daylight, wanders | aether_shard | "Where it walked, the grass is greener the next day." |
| galeling | Galeling | air elemental | a swirl of leaves and dust around two bright eyes | pale, dust brown | skittish flyer | aether_shard | "You hear it first: like a breath held too long." |
| the_faded | The Faded | ghoul (forgotten person) | a hunched person-shape whose face is smudged away | grey, glass cracks at the joints | aggressive at night, flees light | raw_meat | "Not dead. Forgotten so completely that the shape is all that is left." |
| hollow_walker | Hollow Walker | zombie (slow, shambling) | walks with arms out, hollow glass chest | ash grey, empty bright chest | slow, aggressive at night, in groups | raw_meat | "It is walking home. It does not remember where home is." |
| glass_hound | Glass Hound | hound | a back of cracked glass plates that ring when it runs | black, glowing cracks | pack, aggressive at night | raw_meat | "Follow the ringing and you will find the rift." |
| glassbloom | Glassbloom | carnivorous plant monster | a huge glass flower head on a thick stem, root legs | green stem, prism petals | ambush; snaps when close | raw_meat | "It opens to the moon. Do not be the moon." |
| shardweaver | Shardweaver | giant spider | glass legs, threads that catch the light | smoke glass, pale threads | territorial ambush | raw_meat | "Its web is the only map of the cracks." |
| sky_eel | Sky Eel | flying serpent | swims through the air near rifts, fins like glass | night blue, glass fins | passive, drifts | aether_shard | "It fell with the sky and has been trying to swim back up." |

---

## Body-plan features these need (build them as each batch needs them)

- **Horns and tusks** as real curved meshes, styles: sweep, curl (ram), bull, tusks, nose horn, hooks (S36-37, batch 1)
- **Biped ears / nose** (Snatchkin, Faded), **short biped** proportions
- **Wings on quads** (Heath Drake), **wing-arms** (Hill Wyvern), **rib gliders** (Kite Lizard)
- **Plant parts:** gilled cap (Bloomshroom), leaf crown + bark (Archroot), flower head (Glassbloom), root feet
- **Elemental bodies:** floating orbiting shards / flames / leaves, hidden legs, glow core
- **Shells:** snail spiral (Gapshell), spine dome (Thornback), quilted plates (Quilt Pangolin)
- **Blob** body plan (Yolkling), **floating serpent** (Sky Eel)
- **Spawner pools** for the Wilds and the Glassfallen (night / rifts / Undercroft)

## Batches (one per session; each: features, data, bake, `menagerie` shot review, smoke)

1. Horns + tusks system; spawner pools; Wilds animals: greycoat_wolf, ridge_bear, highland_elk, bristle_boar, dire_lynx, thornback_hog
2. Dragons and lizards: heath_drake, hill_wyvern, kite_lizard, jawback_croc, thorn_raptor, rodtail_monitor
3. Folk and monsters: snatchkin, boulder_troll, the_faded, hollow_walker, glass_hound, gantry_sloth
4. Plant monsters: bloomshroom, archroot, glassbloom, loam_roller, wax_bee, shardweaver
5. Elementals and drifters: shard_golem, cinderling, rainwalker, galeling, sky_eel, yolkling
6. Guild hoofs and paws: plumb_ox, hook_goat, forkhorn_elk, shelter_bear, scarline_boar, choir_wolf, tally_badger
7. Small and strange: stilt_owl, marble_newt, gill_otter, knot_python, kiln_newt, bellthroat_vulture, vote_crow
8. Last of the guilds: halfmask_fox, gapshell_snail, market_cat, bell_hare, brood_moa, quilt_pangolin
