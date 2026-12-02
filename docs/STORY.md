# Emberfall: the story

The Prologue, Act One and Act Two of the island story. The quest chains, the people in each village and how they
are linked, and the hooks that carry the player from one village to the next.

The order follows the road the generator builds (`PrologueGen`): **Millbrook → Hollowmere → Emberleaf →
Glimmerwood → the Ashen Causeway**.

---

## The world in one page

**The island is called Emberfall.** Four villages, one road, and in the north, across the Ashen Causeway,
**Ashenhold Keep**, the seat of the king.

**The Emberfall night (twenty years ago).** Good King **Osric** ruled the island fairly. His marshal,
**Malrec**, murdered him in the throne room and set fire to Causeway Town, which stood at the foot of the keep.
The town burned all night and the ash fell on the whole island like black snow. The people still call that
night *the Emberfall*. The burned road to the keep has been called the Ashen Causeway ever since. Queen
**Ysolde** fled south with her baby son and was never seen again.

**King Malrec the Ruthless.** He has ruled for twenty years. Each village pays the **Crown Tithe**:

| Village | What the Crown takes |
|---|---|
| Millbrook | grain, including the seed grain for next year |
| Hollowmere | wool, and the **Levy**: one son of every family at sixteen |
| Emberleaf | cider and coin |
| Glimmerwood | moonstone, dug from under the sacred grove |

Two years ago the tithe suddenly doubled (*the Hard Tithe*). Nobody knows why. The king's tax men, the
**Black Reeves** (black tabards, an iron crown stitched on the chest), live in every village and take what
they want.

**The secret behind everything (revealed in Act One):** Malrec doubled the tithe because the orcs came
across the sea two years ago. He did not fight them. He made a deal: every season a black-sailed ship
comes to the hidden quay under Ashenhold, and he fills it with grain and with **the sons of the Levy**.
The young men were never in the king's army. They were sold. That is where Act Two begins.

**The lost heir.** Queen Ysolde's baby survived. Today he is **Captain Edric Vane**, the king's own
tithe-captain, who rides from village to village collecting the tithe. He does not know who he is.

---

## The cast who travel the whole road

These people appear in more than one village. They are the thread the player follows.

| Character | Who they are | Where they appear |
|---|---|---|
| **Captain Edric Vane** | The tithe-captain. Hard face, quiet voice. Does his duty, but keeps breaking the rules in small, kind ways. Secretly the son of King Osric. | All four villages, Act One, crowned at the end of Act One |
| **Tobin Ashby** | A 12-year-old hay-cart boy from Millbrook. The first person the player meets. Follows the hero to every village "to help". | All four villages |
| **Will Ashby** | Tobin's older brother, 17, taken in the Levy. The player frees him in Hollowmere. | Hollowmere, Emberleaf, Act One |
| **Old Nan Hollis** | Millbrook's herb-wife. Twenty years ago she was the royal midwife. She carried the baby out of the burning keep. | Millbrook; her letters reach Hollowmere |
| **The Four Seals Petition** | Not a person but the thread of the Prologue: a letter to the king that each village signs with its seal. The player carries it. | All four villages |

---

## The Prologue: *The Tithe Road*

**Length:** about 1.5 hours. 18 to 22 minutes of quests in each village, plus the 2 to 4 minute walk
between them.

**The idea:** the player is a stranger walking up the road. In each village they see a different face of
the king's cruelty, help the people, and earn that village's seal on a petition to the king. In
Glimmerwood the four villages send the petition, and the king's answer arrives.

Each village has **5 main quests** (about 18 to 22 minutes). They tell the village's story, add its seal to
the petition, and the last one sends the player down the road to the next village. There are no side quests.

---

### 1. Millbrook, the Harvest Hamlet: *hunger*

**The problem:** the Black Reeve took the seed grain with the tithe. Without seed there is no harvest next
year. Millbrook will starve.

**The feeling:** warm, golden and friendly, the tutorial village. The cruelty is quiet: empty barns,
thin children.

#### People and how they are linked

| NPC | Role | Linked to |
|---|---|---|
| **Elder Marta Greaves** | The village elder, stern and fair. Her husband was hanged for protesting the Hard Tithe. | Mother of Elsie; hates Reeve Slade; old friend of Nan |
| **Hal Brannock** | The miller. Big, gentle, scared of trouble. | Married to Elsie; Odo's rival; the rats are in his mill |
| **Elsie Brannock** | The baker, Marta's daughter. Feeds the orphans in secret. | Hal's wife; Odo once courted her; feeds Tobin |
| **Odo Pike** | A hot-headed farmer who wants to fight the Reeves *now*. | Hal's rival (lost Elsie to him); cousin of Mags the cooper in Emberleaf |
| **Old Nan Hollis** | The herb-wife. Raised the Ashby boys. Carries a twenty-year secret. | Raised Tobin and Will; her sister Agna lives in Hollowmere; was midwife to Queen Ysolde |
| **Tobin Ashby** | The hay-cart boy. Cheerful, brave, too small. | Nan's ward; Will's brother; Elsie feeds him |
| **Reeve Corvin Slade** | The Black Reeve of Millbrook. Greedy, sweaty, deep in debt. | Brother of Sergeant Garrick Slade in Hollowmere; owes money to Guildmaster Pruett in Emberleaf |
| **Captain Edric Vane** (visiting) | Here to take the tithe wagon north. | Slade's commander |

```mermaid
graph LR
  Marta -- mother of --> Elsie
  Elsie -- married --> Hal
  Odo -- rival --> Hal
  Odo -. once courted .-> Elsie
  Nan -- raised --> Tobin
  Nan -- raised --> Will
  Tobin -- brother --> Will
  Marta -- old friend --> Nan
  Slade -- hated by --> Marta
  Edric -- commands --> Slade
```

#### Main quests (about 18 minutes)

1. **A Stranger on the Road** (talk, 2 min). The hero spawns on the road. Tobin's hay cart has lost a wheel.
   Fix it (pick up the wheel in the ditch). Tobin talks the whole way to the square and introduces Marta.
   *Teaches talking, picking up and walking.*
2. **Rats in the Granary** (kill, 4 min). Hal's mill is full of giant rats eating the last of the flour.
   Clear the mill, then the rat queen in the cellar. *Teaches combat.* Hal says the rats came from the warren
   under the mill and opens the Rat Warrens gate to the hero; the hero slays the Rat King in the dungeon
   (see `docs/DUNGEONS.md`), then Hal pays with bread and a first weapon.
3. **The Scarecrow Watch** (collect and kill, 4 min). Crows and wild boars wreck the cabbage fields at the
   edge of the meadow. Odo hands the hero a pitchfork: "If the Reeves won't guard us, we guard ourselves."
   Odo is the first voice of rebellion.
4. **The Seed Grain** (sneak, 5 min). Marta asks the hero to take the seed sacks back from the tithe wagon
   parked at the north gate, without bloodshed. At the wagon, **Captain Edric Vane** catches the hero
   with a sack in hand. A long look. Then: *"The wagon was counted at forty sacks. I count forty-one. Take the
   extra one, it's a mistake."* He turns his back. (Edric's first mercy.)
5. **The First Seal** (talk, 3 min). Marta writes the **Four Seals Petition** to the king: *give back the
   seed grain, end the Hard Tithe, return the sons of the Levy.* She seals it with Millbrook's wheat seal.
   *"Alone, the king hangs us. Four villages together, he has to listen. Take it to Headwoman Brenna in
   Hollowmere."*

#### Link to the next village

Marta's petition goes to Hollowmere. Tobin begs to come: his brother **Will** was taken in the Levy and is
held at the Hollowmere garrison. *"Please. I just want to see him."*

---

### 2. Hollowmere, the Shepherd's Hold: *stolen sons*

**The problem:** every family must give a son at sixteen. They are marched north across the Causeway "to
serve the king", and no son has ever written home.

**The feeling:** grey stone, cold wind, proud and suspicious people. They don't trust strangers from the
meadow.

#### People and how they are linked

| NPC | Role | Linked to |
|---|---|---|
| **Headwoman Brenna Flint** | The village head. Iron-hard. Her son Davin was taken in last year's Levy. | Mother of Lissa and Davin; sister of Tam (miner in Glimmerwood) |
| **Lissa Flint** | A weaver, Brenna's daughter. In love with Will Ashby (they met at the harvest fair). | Brenna's daughter; loves Will |
| **Bram Cotter** | Old shepherd, wise and slow. Twenty years ago he and his wife raised a foundling who was taken into the king's service at twelve. That boy is Edric. | Agna's husband; foster-father of Edric |
| **Mother Agna Cotter** | Healer. Nan Hollis's sister. | Bram's wife; Nan's sister; nursed baby Edric |
| **Sergeant Garrick Slade** | The garrison sergeant. A true brute who enjoys his work. | Brother of Reeve Corvin Slade in Millbrook; serves under Edric |
| **Will Ashby** | The Millbrook boy, held in the Levy pen. | Tobin's brother; loves Lissa; raised by Nan |
| **Pip** | Bram's sheepdog. Follows the hero during the wolf quests. | Bram's dog (every child in the hold loves him) |

```mermaid
graph LR
  Brenna -- mother of --> Lissa
  Brenna -- mother of --> Davin["Davin (taken)"]
  Lissa -- in love --> Will
  Bram -- married --> Agna
  Agna -- sister --> Nan["Nan (Millbrook)"]
  Bram -- raised --> Edric
  Garrick -- brother --> Corvin["Corvin Slade (Millbrook)"]
  Edric -- commands --> Garrick
```

#### Main quests (about 20 minutes)

1. **Wool and Warnings** (talk, 2 min). Brenna reads the petition and laughs. *"Millbrook bakers want to
   write letters to a king. Prove you're worth trusting first, stranger."* She sends the hero to Bram.
2. **The Grey Howl** (kill, 6 min). Wolves are taking sheep from the high pastures. With Pip the dog, track
   the pack up the hill, kill the wolves, then the alpha, **Old Greymuzzle**, at the mountain lookout.
   From the lookout the hero sees the whole road north, and the black smoke from Ashenhold.
3. **Letters That Never Came** (sneak, 5 min). Back in the hold, the mothers say no son has ever written
   home. Brenna asks the hero to search Sergeant Garrick's office in the garrison. The hero finds the **Levy
   Ledger**: every boy's name, and next to each the words **"Shipped. Ashenhold Quay."** *Shipped where?*
   (First real hint of Act Two. Nobody in the village understands it yet.)
4. **The Levy Pen** (rescue and escort, 5 min). Will Ashby is marched out at dawn. Lissa and Tobin beg the
   hero to free him tonight. Break the lock, fight the guards, and run with Will to the ford south of the
   hold. At the ford stands **Captain Edric Vane**, on his horse, alone. He looks at Will. *"The Levy counts
   by name. I'll write that this one drowned in the ford. Go to Emberleaf. Find Rosalind at the Copper
   Kettle. Tell her Vane sent you."* (Edric's second mercy.)
5. **The Ram's Horn Seal** (talk, 2 min). Brenna sees the ledger and the rescued boy. She seals the
   petition with the ram's horn: *"My Davin was 'shipped'. I want to know where."*

#### Link to the next village

Edric's words point to Emberleaf: *find Rosalind at the Copper Kettle.* Will, Lissa and Tobin come along.
The road to Emberleaf is the longest, through the autumn woods, past three woodcutter huts.

---

### 3. Emberleaf, the Cider Town: *coin and betrayal*

**The problem:** Emberleaf is rich and comfortable. The Cider Guild cooperates with the Crown, and the
Guildmaster sells rebels to the Black Reeves for silver. But under the inn a secret resistance waits:
**the Orchard Hand**.

**The feeling:** golden woods, copper lamps, music and cider, and the sense that someone is always
listening.

#### People and how they are linked

| NPC | Role | Linked to |
|---|---|---|
| **Rosalind Thorne** | Owner of the Copper Kettle inn and secret leader of the Orchard Hand. Twenty years ago she was Queen Ysolde's lady-in-waiting. | Knew Queen Ysolde and King Osric; Fenn's mentor; Edric sends people to her |
| **Guildmaster Aldous Pruett** | Head of the Cider Guild. Fat, charming, a collaborator. Paid per rebel he reports. | Fenn's father; Corvin Slade owes him money; partner of Overseer Crane in Glimmerwood (moonstone trade) |
| **Fenn Pruett** | Pruett's son. Secretly a member of the Orchard Hand. | Son of Aldous (hates what he does); Rosalind's pupil |
| **Mags the Cooper** | Barrel-maker and smuggler. Hides rebels in empty cider barrels. | Odo Pike's cousin (Millbrook); works with Rosalind |
| **Jory the Woodcutter** | A hermit in the third hut on the road. Ex-soldier. He was in the throne room on the Emberfall night. | Saw Malrec kill Osric; Rosalind knows his guilt |
| **Cinder** (horse) | Queen Ysolde's dapple-grey mare, hidden twenty years in a cellar stable behind the cooperage. The hero's first mount. | Rosalind kept her; Fenn grooms her; Mags's cooperage hides the stable |
| **Will Ashby** (arrives) | Joins the Orchard Hand here. | Tobin, Lissa, Nan |

```mermaid
graph LR
  Rosalind -- served --> Ysolde["Queen Ysolde (gone)"]
  Rosalind -- mentor --> Fenn
  Aldous -- father --> Fenn
  Aldous -- creditor --> Corvin["Corvin Slade (Millbrook)"]
  Aldous -- trades with --> Crane["Overseer Crane (Glimmerwood)"]
  Mags -- cousin --> Odo["Odo Pike (Millbrook)"]
  Mags -- smuggles for --> Rosalind
  Jory -- witnessed --> Osric["King Osric's murder"]
```

#### Main quests (about 22 minutes)

1. **The Copper Kettle** (talk, 2 min). Rosalind serves the hero cider and denies everything. *"Vane? Never
   heard of him."* Then quietly: *"If you're truly sent, prove it. Go to the woodcutter's hut on the south
   road and bring me what Jory keeps under his floor."*
2. **The Third Hut** (travel and kill, 6 min). Back down the road into the autumn woods. Jory's hut is
   surrounded by giant forest spiders. Clear them. Jory gives the hero an old **royal guard's badge**,
   blackened by fire, and tells his story: *"I held the door while Malrec did it. I've chopped wood for twenty
   years trying to forget."*
3. **Bad Apples** (investigate, 5 min). Back in town, Rosalind trusts the hero now. Someone is betraying
   the Orchard Hand, and Fenn suspects his own father. Search Pruett's counting house (Fenn leaves a window
   open). Find his ledger: silver paid per rebel, and the crates of Glimmerwood moonstone he ships north
   with **Overseer Crane**.
4. **The Captain's Face** (talk, cutscene, 3 min). Edric Vane rides in for the cider tithe and drinks at
   the Copper Kettle. Rosalind sees him close for the first time and drops a cup. Later, alone, she tells
   the hero: *"He has Osric's face. Ysolde's baby... it can't be."* She gives the hero half of a broken
   **seal ring** with the royal mark: *"Ysolde broke it in two the night she fled. She took the other half
   to the moonstone grove. If the halves meet, the stone will remember."*
5. **The First Pressing** (defend, 6 min). The harvest festival. Pruett has sold out the Orchard Hand, and
   Black Reeves attack the square during the dance. Defend the town with Will, Fenn and Mags. Pruett flees
   north to Glimmerwood with his moonstone crates. The townsfolk, not the guild, seal the petition with the
   **copper apple**.
6. **Ysolde's Mare** (reward quest, 4 min). The morning after the festival the Copper Kettle is shut and
   Rosalind waits at the back door with a lantern. *"The road to Glimmerwood is two days on foot. You
   won't have two days."* She leads the hero behind **Mags's cooperage** and down a barrel-lined cellar
   stair to a hidden stable, where a dapple-grey mare stands in the dark: **Cinder**, Queen Ysolde's own
   horse. Rosalind has fed and hidden her for twenty years, because *"the one who rides her is the one
   the Crown will come for."* Cinder will not take a bridle from strangers. **The test:** Fenn, who has
   groomed her in secret since he was a boy, shows the hero how to calm her (walk up slowly, let her
   smell the copper apple from the petition seal). Then a Black Reeve patrol, tipped off by a Pruett
   informer, breaks in. Hold the cellar door for 60 seconds while Cinder shies and stamps, and she
   settles at the hero's side. Rosalind hands over Ysolde's old saddle, worn at the left stirrup:
   *"Ride her gently. She remembers the queen."* **Reward: the horse mount, Cinder** (the hero can mount
   and dismount anywhere outdoors). The questline ends here; the quest level for Emberleaf is granted.

#### Link to the next village

Pruett has fled to Glimmerwood with the stolen moonstone. The other half of the seal ring is there. And
Rosalind says: *"Glimmerwood's Keeper can send a message to the king faster than any rider. Take the
petition to Seraphine."* The hero rides out on **Cinder**, Ysolde's mare, the first mount in the game.

---

### 4. Glimmerwood, the Moonstone Grove: *truth and memory*

**The problem:** the Crown digs moonstone from under the sacred grove. The grove is dying and its
light is going wild: wisps and crystal wraiths walk the woods at night.

**The feeling:** night, mist, fireflies, glowing seams, quiet magic. The place where secrets come out.

#### People and how they are linked

| NPC | Role | Linked to |
|---|---|---|
| **Keeper Seraphine Vale** | Elf, keeper of the moonstone grove. Can read memories kept in moonstone. Twenty years ago she sheltered Queen Ysolde, who died here. | Ilyra's aunt; holds the other half of the ring; knew Ysolde |
| **Ilyra Vale** | Seraphine's niece and apprentice. Impatient; wants to fight, not wait. | Seraphine's niece; becomes friends with Lissa |
| **Overseer Haldren Crane** | Runs the Crown's moonstone mine. Cold, clever, loyal only to Malrec. | Pruett's partner; works the miners to death |
| **Tam Flint** | A miner from Hollowmere, forced into the mine. | Brenna's brother (Lissa's uncle) |
| **Old Wick the Lamplighter** | Lights the crystal lamps every evening and knows every rumour. Comic relief. | Knows everyone; was a boy in Causeway Town on the Emberfall night |
| **The Moonmoth** | Seraphine's great glowing moth, which carries messages to any place she has seen. | Seraphine |

```mermaid
graph LR
  Seraphine -- aunt --> Ilyra
  Seraphine -- sheltered --> Ysolde["Queen Ysolde (died here)"]
  Crane -- partner --> Pruett["Pruett (fled here)"]
  Crane -- enslaves --> Tam
  Tam -- brother --> Brenna["Brenna (Hollowmere)"]
  Ilyra -- friend --> Lissa
  Wick -- survived --> Emberfall["the Emberfall night"]
```

#### Main quests (about 22 minutes)

1. **Lights in the Dreaming Trees** (explore and kill, 5 min). The road into Glimmerwood is full of
   wild wisps that pull travellers off the path. Ilyra finds the hero fighting them and leads them in.
2. **The Bleeding Grove** (kill, 6 min). The mine has dug too deep and the grove's heart-crystal is cracking.
   Fight through the crystal wraiths in the mine. Free **Tam Flint** and the other miners. Overseer Crane and
   Pruett escape north with the moonstone, toward Ashenhold.
3. **What the Stone Remembers** (cutscene, 4 min). Seraphine takes the half ring and joins it with the half
   Ysolde left at her grave in the grove. The heart-crystal shows the **Emberfall night**: Malrec's knife,
   Osric falling, Jory holding the door, Queen Ysolde running through the flames, **Nan Hollis** carrying
   the baby out through the kitchen gate. Then the baby, years later, a twelve-year-old shepherd boy in
   Hollowmere, taken by the Reeves. **Edric.** Now the player knows. Edric doesn't.
4. **The Four Seals** (gather, talk, 4 min). The elders come to Glimmerwood for a night meeting in the
   square: Marta from Millbrook, Brenna from Hollowmere (who finds her brother Tam), Rosalind from
   Emberleaf, and Seraphine. The petition gets its fourth seal, the **moon-and-star**. Seraphine gives it to
   the Moonmoth, which flies north into the dark, toward the king.
5. **The King's Answer** (cutscene, 3 min, **end of the Prologue**). At dawn a rider comes down the
   north road under the king's banner. It's **Edric Vane**, carrying the king's reply. He reads it aloud
   in the square:

   > *The villages of Millbrook, Hollowmere, Emberleaf and Glimmerwood are declared traitors to the Crown.
   > The tithe is tripled. Every elder whose seal is on this letter will hang at the Ashen Causeway in seven
   > days. Captain Vane will bring them.*

   Silence. The elders don't run. Edric rolls the letter up slowly and looks at the hero. *"He sent me
   because he knows I always obey."* A long pause. *"Rosalind dropped her cup when she saw me. The Keeper
   wept. You all look at me like you know something. Tell me."*

   **Title card: *The Tithe Road. Prologue complete.***

---

### Prologue timing

| Part | Quests | Walk |
|---|---|---|
| Millbrook | ~18 min | |
| Road to Hollowmere | | ~2.5 min |
| Hollowmere | ~20 min | |
| Road to Emberleaf (the 3 huts) | | ~3.8 min (+ quest 2 returns to it) |
| Emberleaf | ~22 min | |
| Road to Glimmerwood | | ~3.0 min |
| Glimmerwood | ~22 min | |
| **Total** | **~82 min** | **~10 min** |

The whole Prologue takes about 1.5 hours. Each village fits inside the 15 to 30 minute target.

---

## Act One: *The Ruthless Crown*

**Length:** about 2 to 3 hours. The seven days until the hanging. It ends with the king's death and a new
king.

### Chapter 1: Seven Days
Edric hears the truth: the memory in the stone, Nan's confession (she rides up from Millbrook), Bram and
Agna, who raised him, and Jory, who held the door. He refuses it at first: *"I'm a shepherd's foundling with
a captain's coat."* Then he takes off the coat. He will not bring the elders to the gallows. But he won't
lead a rebellion either, not yet.

### Chapter 2: Raising the Four
Each village gives what it has. These are short quests back in the villages the player already knows:
- **Millbrook:** food for an army, and Odo Pike's farmers with pitchforks. Reeve Corvin Slade is caught; he
  can be spared (he gives up the keep's patrol routes) or handed to the village.
- **Hollowmere:** shepherds who know the hill paths, and archers. Sergeant Garrick Slade holds the garrison.
  Boss fight. Garrick dies cursing his soft brother.
- **Emberleaf:** Mags's barrels of *fire-cider* (it burns) and the Orchard Hand's spies.
- **Glimmerwood:** moonstone wards that blind the king's crossbowmen; Ilyra's archers.

### Chapter 3: The Hidden Quay
The rebels sneak under Ashenhold to free the latest Levy boys before the hanging. At the hidden quay they find
the boys **in cages**, waiting for a ship. And they find the second ledger, in the king's own hand:

> *Tribute to the Sea-Lord of Drakmar. Spring: 400 sacks of grain, 30 young men. Summer: ...*

Brenna's son Davin is not in the cages. He was shipped a year ago. Nobody knows what the Sea-Lord is.
(The answer comes in Act Two.)

### Chapter 4: The Ashen Causeway
The day of the hanging. The four villages march up the burned causeway together. A big open battle against
the king's army, with Overseer Crane as a boss among the moonstone carts. Pruett tries to switch sides at
the last moment, and his son Fenn has to decide his father's fate.

### Chapter 5: Ashenhold Keep
A dungeon through the keep (a 5-player party run, like the dragon raid). Ends in the throne room.

**Boss: King Malrec the Ruthless.** An old soldier in black iron, not a wizard. Phase 1: sword and shield,
the king's guard. Phase 2: he sets the throne room on fire, as he did twenty years ago (the floor burns in
patches, the *Emberfall* returns). Phase 3: desperate and alone, he fights Edric one on one while the party
holds off the guards.

His last words, on the floor:

> *"You think I'm the monster? Two years ago their ships came. Black sails, as far as the eye could see. I
> had no army that could stop them, so I paid. Grain and boys, and the island lived. Who pays now, little
> shepherd king? ...They'll come for the tribute. And there will be nothing waiting."*

### Chapter 6: The Crowning
On the Ashen Causeway, where Causeway Town burned, the four elders crown Edric. Not with Malrec's iron crown,
which he throws into the sea, but with a simple circlet made by the four villages: Millbrook wheat-gold,
Hollowmere horn, Emberleaf copper and a Glimmerwood moonstone.

The Four Seals Petition becomes the **Four Seals Charter**: the king rules together with a council of the
four villages, and the Levy is ended forever. Edric's first words as king:

> *"Malrec ruled by fear and paid in other people's lives. We won't. Whatever is coming from the sea, we
> face it together."*

**Final scene of Act One:** Bram on the Hollowmere lookout, staring at the sea. The season of the tribute
ship comes and goes. **No ship comes.** Only silence, and the wind from the east. *Act One complete.*

---

## Act Two: *Black Sails*

**Length:** about 3 hours. The orcs, their island, and the war that is coming.

### The wreck

A storm. In the morning Tobin runs into the village shouting: a ship is broken on the rocks of the
eastern shore. A black-sailed ship, the tribute ship that never came.

On the beach lie dead orcs of **two very different kinds**:
- **Huge orcs in spiked armour**, twice the size of a man, with glowing red veins and swollen muscles.
- **Thin grey orcs in chains**, with a burned rune on their chests, so starved their bones show.

And one is still alive: a thin, grey, branded orc, half-drowned, holding a broken oar. He has killed the
huge orc beside him. His name is **Gorrim**.

### Gorrim's story: the island of Drakmar

> *"The ship didn't sink in the storm. I sank it. I put it on the rocks so it could never reach your shore.
> We were the cargo, and so were you."*

**Drakmar** is a volcanic island far to the east. Once the orc clans were free and ruled by the
**Hearthmothers**, a council of clan elders, in a way not so different from the Four Seals.

Thirty years ago a warlord named **Vorgath** climbed down into the fire-rift under the great volcano and
came back with a black, burning stone in his chest: **the Maw**. The Maw gives him one terrible power: **he
can drink the life of anyone who bears his brand, and give that life to whoever he chooses.**

Vorgath made the orcs into two kinds:
- **The Branded** (the lower class): slaves marked with the Maw rune. Their life drains slowly away to the
  throne. They grow grey and thin, their hair goes white, they die young. They dig, haul and row. Their
  children are branded at birth.
- **The Gorged** (the upper class): Vorgath's loyal warriors and chiefs. They drink the stolen life as a
  reward. They grow huge and strong, they don't age, and they heal from almost anything. But the life wears
  off, and they always need more. They are not free either: they are addicted to the Maw's gift.

At the top sits Vorgath, now called **the Undying**, who hasn't aged a day in thirty years, and grows
stronger every time a slave dies.

**Why they're coming:** Drakmar is running out of life. The Branded die faster than children are born.
The Maw is always hungry, and the Gorged are always hungry. Vorgath has found the answer: **the continent**,
millions of lives across the sea. The Emberfall tribute was a test. Human life is *rich*, and the boys
Malrec sent are now branded and rowing his ships. Vorgath is building a fleet, **the Black Tide**, and the
island of Emberfall is the stepping stone: close to the continent, with a harbour and food. It will be the
first thing he takes.

**Gorrim himself:** he was a Hearthmother's son, branded at fifteen for refusing to bow. His sister
**Yeska** is still on Drakmar, in the slave pits. He has met a young human slave named **Davin** who rows
on the same ships (Brenna's son, alive!).

### The twist: the brand still connects him

Gorrim is getting weaker every day, even with food and rest, because the brand still drains him across the
sea. Worse: **Vorgath can feel through the brand where his slaves are.** He knows the ship sank. He knows
someone survived. And now he knows where.

### Act Two chapters

1. **The Wreck.** Fight the crabs and scavengers on the wreck and find Gorrim. Back in the village, Odo
   Pike and the angry villagers want to kill "the monster". The player defends him (a choice that changes
   how some villagers treat the hero for the rest of the act).
2. **Breaking the Brand.** Gorrim is dying. Keeper Seraphine tries to cut the brand's link with
   moonstone, a dangerous ritual. A vision: Vorgath on his throne, turning his head, *looking straight at
   the hero*. The link is broken; Gorrim lives. Now the island knows moonstone can break the brand. So
   does Vorgath.
3. **Smoke on the Horizon.** From the three mountain lookouts (one quest each), the scouts see the first
   ships of the Black Tide gathering at the edge of the sea.
4. **The Collector.** A single huge ship arrives to "collect the missing tribute". Its captain is a Gorged
   champion, **Ruuk the Collector**. Boss fight at the beach. When he dies, the life inside him bursts out
   and, for a moment, the branded rowers on his ship feel it come back. Some of them join the island.
5. **The Crossing.** King Edric, the Four Seals council and Gorrim make a plan: you can't win against an
   endless fleet on the beaches. You have to take the war to Drakmar, free the Branded and break the Maw.
   The island builds its first warship from Emberleaf timber and Glimmerwood moonstone. Act Two ends as the
   ship sails east, with Gorrim at the bow, toward the volcano glowing on the horizon.

### The theme of Act Two

Malrec and Vorgath are the same idea at two different sizes: **a ruler who makes the weak pay with their
lives so the strong can stay strong.** Malrec did it with taxes and the Levy; Vorgath does it with magic.
The Four Seals Charter is the answer to both, and it's why Gorrim, a son of the Hearthmothers, trusts
Edric.

---

## Open hooks (for later acts)

- **Vyrathax, the Cinder Tyrant.** The Maw could be a shard of the dragon's burning heart, torn out long ago.
  Vyrathax would want it back, which makes the dragon raid part of the story: wake the dragon, or kill it,
  before Vorgath learns to drink a dragon's life.
- **Davin Flint** rows in the Black Tide. Rescuing him is a personal quest for Brenna and Lissa.
- **Yeska and the Hearthmothers** hide in the slave pits of Drakmar. They're the orc resistance in Act Three.
- **The continent** has kingdoms who ignored the island for twenty years. Act Three could be about making
  them listen, another Four Seals Petition, this time for the whole world.
- **Corvin Slade**, if he was spared, could betray the island to Vorgath, or die redeeming himself.
