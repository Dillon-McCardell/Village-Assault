# Village Assault

Village Assault is a two-player strategy game seen from the side, built with Godot 4.
Recruit an army, tunnel under the battlefield for gold, and tear down the enemy's
Village Hall before they tear down yours.

![Brutes and Grunts fighting at the foot of a hill while a Miner keeps his distance and arrows fly, with the troop shop open](./docs/images/battle-and-shop.png)

It's an early alpha. A full match works from the lobby to the rematch, and the art is
still going in: the Grunt, Brute and Miner are finished, and the other two troops are
plain blocks for now.

## Gameplay Highlights

- Two players, each on their own computer, or two windows on one.
- A new battlefield every time you host, with hills, overhangs, caves and hidden gold.
- Five troops: Grunt, Ranger, Brute, Scout and Miner.
- Four orders for any group of troops: Move, Advance, Defend and Retreat.
- Brutes swing a mace that knocks enemies flat, up to three at a time.
- Rangers shoot arrows that arc over hills, but only at enemies your team can see.
- Miners dig tunnels, haul gold home and build ladders wherever they need one.
- Fog of war hides whatever your troops can't see, above and below ground.
- Destroy the enemy Hall to win, then vote for a rematch.
- If a player's connection drops, the match pauses and picks up where it left off.

## Play

Download the Windows installer or Mac disk image from
[Releases](https://github.com/Dillon-McCardell/Village-Assault/releases/latest). The
release page explains the warning shown on first launch. When a newer version is out,
the main menu shows a **Download version** button.

![Main menu](./docs/images/main-menu.png)

1. One player selects **Host**, picks a map size and whether to use fog of war, then
   selects **Start Hosting**. Maps go from 64×20 to 128×60 blocks.
2. The other player selects **Join** and enters the host's IP address. Both computers
   need to be on the same network. For two windows on one computer, keep `127.0.0.1`.
3. Once both players are in the lobby, the host selects **Start Game**.
4. Open the **Shop** and buy troops. They defend where they appear until you give them
   an order.

If joining fails, check that the host's firewall allows Village Assault. It uses UDP
port 12345.

## Controls

| Input | Action |
|---|---|
| Left click | Select a troop |
| Left drag | Select every troop in a box |
| Shift + left click or drag | Add or remove troops from the selection |
| Right click | Send the selected troops there, while Move is the chosen order |
| Right drag, WASD or arrow keys | Move the camera |
| Mouse wheel, Q/E, + or - | Zoom |
| Order buttons | Move, Advance, Defend or Retreat |
| Troop buttons and arrow | Command one troop type, or pick individual troops |
| Role | Give Miners a Dig or Harvest job, or set auto-harvest |
| Escape | Pause or resume for both players |
| F11 | Full screen |

**Settings**, in the main and pause menus, has full screen and a debug overlay with the
frame rate, connection status and a log.

## How to Play

### Troops

| Troop | Cost | Health | Damage | Defense | Good at |
|---|---|---|---|---|---|
| Grunt | $10 | 10 | 1 | 0 | Being cheap and brave |
| Scout | $12 | 25 | 2 | 0 | Seeing farther than anyone else |
| Ranger | $15 | 40 | 3 | 5 | Shooting from 10 blocks away |
| Brute | $25 | 150 | 6 | 20 | Knocking down groups. He walks 20% slower than a Grunt, and he's two blocks wide and tall, so he needs bigger tunnels |
| Miner | $70 | 5 | 1 | 0 | Digging and hauling gold. Up to 6 per team |

Defense is subtracted from each hit, but every hit does at least 1 damage.

![A Brute winds up and knocks a Grunt off his feet](./docs/images/brute-blow.gif)

A Brute takes almost a second to wind up, so his blow is slow but hard to stand up to.
Anyone it knocks down lies dazed for a moment before getting up. On a ladder it only
hurts, so nobody is thrown past him.

Troops you buy appear in a puff of smoke behind your Village Hall.

### Orders

- **Move** sends troops to the spot you right click, or as close as they can get. You
  can only send them through tunnels you've explored. A green check means the order was
  accepted, and a red X means they'll keep doing what they were doing.
- **Advance** marches toward the enemy and fights anyone in the way, then the Hall.
- **Defend** holds a position and fights enemies that come near.
- **Retreat** runs home without stopping to fight.

### Gold, Tunnels and Ladders

![One Miner digs, one hauls gold through a tunnel and one climbs a ladder, with the Role menu open](./docs/images/mine-and-ladder.png)

You start with $100 and earn $1 every 10 seconds. The real money is underground: each
load of gold a Miner brings home is worth $20.

Select Miners, open **Role** and choose **Dig** or **Harvest**. Click or drag over the
blocks you want, then confirm. Dig has to start from open ground or a tunnel, and
Harvest needs gold your troops have seen. Several Miners split a job between them.

You can dig into the dark, but nothing tells you what is in there: hidden gold and caves
take orders just like soil. If a Miner finds gold where you told him to dig, or it gets in
his way, he does the rest of the job, then jumps and waves his pickaxe until you decide
what to do about it. To let him decide, turn on **Auto-harvest gold** in **Role**, for one Miner
or a group. A digging Miner then switches to the first gold he uncovers.

Miners build ladders when they can't walk out of a hole. Any troop that fits can
climb them, and so can your enemies. A Brute needs a shaft two blocks wide. A ladder
that no longer leads anywhere falls apart.

![Two Grunts meet on a ladder and stab at each other until one falls](./docs/images/ladder-duel.gif)

### Winning

Each team's Hall has 1,000 health, shown in the upper right. Send troops with
**Advance** and they'll attack it once no enemies are in the way. Miners don't attack
buildings, and nobody can dig out the ground under a Hall.

The match ends when a Hall falls. If both fall at the same moment, it's a draw. When
both players choose **Rematch**, a new match starts on the same map. Either player can
return to the lobby instead.

### Losing Connection

- If the player who joined drops out, the match pauses. They can join again from the
  main menu and get their team, money and troops back.
- If the host drops out, the other player's game keeps trying to reconnect every five
  seconds.

The rest of this page is for working on the game.

## Requirements

- [Godot 4.5 or newer](https://godotengine.org/download)
- Standard Godot build; .NET is not required.
- Python 3 for the multiplayer test harnesses.
- [Aseprite](https://www.aseprite.org), only to change the troop or ladder art.

## Run the Game

### Godot Editor

1. Import `./village-assault/project.godot` in Godot.
2. Run the project. The startup scene is
   `res://scenes/boot_menu.tscn`.

### Command Line

From the repository root:

```sh
godot --path ./village-assault
```

Set `GODOT_BIN` when Godot is not available on `PATH`:

```sh
GODOT_BIN=/path/to/Godot ./tools/run_local_multiplayer.sh
```

The local multiplayer launcher opens two independent windows at the main menu. Use the
normal Host and Join controls to exercise the complete flow manually.

## Project Layout

```text
village-assault/          The Godot project
  assets/                 Troop, terrain and UI art, with a README in each folder
  scenes/                 Main menu, lobby, game, troops and overlays
  scripts/
    game.gd               Selection, orders, spawning and match flow
    game_state.gd         Teams, money, match phase and reconnect state
    test_unit.gd          What every troop shares: orders, movement and combat
    network/              Hosting, joining and reconnecting
    troops/               The troop list, each troop type, vision and sprites
    combat/               Arrows and fallen troops
    structures/           Village Halls
    world/                Terrain, ore, fog, pathfinding and ladders
    ui/                   Shop, orders, mining, pause and result screens
    shop/                 Prices and stats
    settings/, camera/    Player preferences and the camera
    testing/              Support for scripted test sessions
    tools/                Generators for the UI art and app icon
  test_sessions/          Scripted gameplay scenarios (JSON)
  tests/                  GdUnit4 tests
tools/
  run_all_tests.sh        Every automated test
  run_local_multiplayer.sh
                          Two windows at the main menu for manual testing
  run_test_session.py     Plays a scripted scenario with one or two players
  build_troop_art.sh      Exports the troop art from Aseprite
  build_release.py        Builds the installers
art/                      The styles each troop was chosen from
docs/architecture.md      Which script owns which rule, and its tests
```

The host decides everything that affects the match. The other player's game shows the
state it receives.

`project.godot` registers five autoloads:

| Autoload | Purpose |
|---|---|
| `NetworkManager` | Hosting, joining, disconnects and reconnection |
| `GameState` | Teams, money, world settings, match phase and reconnect state |
| `UserSettings` | Full screen and debug overlay preferences |
| `DebugConsole` | The log in the debug overlay |
| `TestHarness` | Runs scripted sessions for automated tests |

[AGENTS.md](./AGENTS.md) explains the rules each system depends on.

## Testing

Run the canonical verification command from the repository root:

```sh
GODOT_BIN=/path/to/Godot ./tools/run_all_tests.sh
```

It runs the GdUnit4 suite, then reconnect checks and scripted two-player matches that
cover mining, Hall attacks, arrows, Grunt, Brute and Miner animation, ladders, rematches
and a battle with 200 troops. Commits run it too once Git hooks are on:

```sh
git config core.hooksPath .githooks
```

See [TESTING.md](./TESTING.md) for running one suite at a time, and
[village-assault/test_sessions/README.md](./village-assault/test_sessions/README.md) for
writing scenarios.

## Releases

`./tools/build_release.py --version 0.1.0` builds both installers into `dist/` on a
Mac. It needs Godot's export templates and `brew install makensis`.

To release, push a version tag such as `v0.1.0` or `v0.1.0-alpha`. GitHub Actions builds the
installers, installs and plays them on Windows and Mac machines, and drafts a
release. Check the draft, then publish it. Players then see a Download button in the
main menu.

## Current Limitations

- Matches need exactly two players, and there's no computer opponent.
- Joining needs the host's IP address. Finding games by name and playing over the
  internet are planned in [#57](https://github.com/Dillon-McCardell/Village-Assault/issues/57).
- Defenses and turrets are in the shop but can't be bought yet.
- The Ranger and the Scout don't have finished art yet, and there's no sound.

The [roadmap](https://github.com/Dillon-McCardell/Village-Assault/issues/41) shows what's
next.
