# Shardbound: lore guide

Where the story lives in the game, what is true, and how to add more. **Contains the whole mystery.** Background and design per guild: `docs/GUILDS.md`.

## Where players meet the story

| What | Where in the world | Data | Code |
|---|---|---|---|
| **Memory shards** (20) | Ancient ruins, two per district | `data/lore.json` → `shards` | `scripts/world/ruin_site.gd` |
| **Guardians' last words** (10) | Spoken as each guardian falls | `data/lore.json` → `guardian_truths` | `hud.gd` `show_guardian_truth` |
| **Explorer notes** (30 + 1) | Camps with a lantern and pennant, three per district | `data/explorer_notes.json` | `scripts/world/explorer_note.gd`, `hud.gd` `show_note` |
| **Buildings** | Azure Concord, Skyforge | `data/architecture.json` | `scripts/world/architecture.gd` |

Everything found is kept in the journal (**J**). The notes are saved by id in `notes_read`.

## What is true

1. The Accord had ten seats: nine guilds, and the citizens. The Veilmind were not a guild yet.
2. In the lean years the nine guilds stopped paying their tenth. Only the citizens' seat objected.
3. The nine paid the Veilmind to make the city forget that seat. The price was the seat itself.
4. A debt with no name could not be written down. On the Night of Falling Glass the sky cracked.
5. The most completely forgotten people fell through. They are the Riftwalkers. **The player used to live here.**

## What the notes add

Each guild has one writer with three pages: an old story, the lean years or the Night, and what is left. Every writer holds one piece of the truth and is a little ashamed of it.

| Guild | Writer | The piece they hold |
|---|---|---|
| Azure Concord | Ansel Thwaite, clerk | The ruling went blank. A cup is filed under a tenth party. |
| Thornwild Pact | Old Hesk, tracker | They stopped paying first, and lied about why. |
| Skyforge | Nan Tolliver, rigger | The engine was aimed at an empty sky, with nine signatures. |
| Rotbloom | Ismay Tull, ring-gardener | Ten thousand names came with no bodies. Their rings lean outward. |
| Gilded Tally | Bram Oakes, teller | All nine debts run to one blank name. He wrote the receipt. |
| Cinderhorde | Yeva Coll, drummer | Their singer burned the falling sky. They know half a song. |
| Stormroot | Imre Sallow, vote-keeper | A guest's vote would have made it twelve to eleven. |
| Veilmind | A mask-seller | They did it, then did it to themselves. |
| Verdant Wardens | Liesl Orrin, night-shepherd | Ten chairs under the grove, the plain one worn smooth. |
| Quickgene | Philippa Dace, ward nurse | The Chimera was made to fill the seat, and remembers a voice. |

**Threads that cross guilds.** Keep these consistent in new writing:

- **The baker of Lantern Street**, who came in off the street and sat down. No writer can remember her name, and no text should ever give it.
- **The blue cup**, chipped at the lip.
- **The song.** The Cinderhorde sing lines 1 and 3, the Wardens lines 2 and 4:
  > Bank the ember, bar the door,
  > set the table, lay one more.
  > Let the mountain keep its bed,
  > someone's coming with the bread.
- **Nine and ten.** Officials say nine. Anyone who counted for themselves says ten.

Reading all thirty unlocks *The Tenth Cup*, in the player's own handwriting.

## Adding or changing a note

Edit `data/explorer_notes.json`. Text changes need no code.

- `id` is stored in saves: never rename or reuse one.
- `guild` picks the district and pennant colour. `part` (1 to 3) picks the inner, middle or outer camp.
- `text`: under 900 characters, `\n\n` between paragraphs, `*stars*` for italics.
- A fourth note for a guild also needs a fourth entry in `RADII` and `ANGLES` in `explorer_note.gd`, and the smoke test expects exactly three.
- Positions are worked out from the world seed, kept dry and clear of buildings, trees and arenas.

## Rules for new writing

- **Original only.** Don't retell or quote Magic: The Gathering novels, cards, characters or places. The Ravnica art library is private reference for light, material and mood. Its images never go into the game or this repository.
- Check new names against Magic card names.
- Writers are ordinary people, not leaders. Give them a job, a habit and something they'd rather not say.
- Don't let anyone explain the whole mystery. The player should be the one to put it together.
