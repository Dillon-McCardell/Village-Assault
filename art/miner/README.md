# Miner Concepts

How the Miner's look was chosen (#70). Everything here is a concept; the finished art is
`village-assault/assets/troops/miner_lvl1.aseprite`, and `miner_loaded_lvl1.aseprite` with
a sack of gold.

## Style

He should look like a burly dwarf without being one, small enough for a one-block tunnel,
with a pickaxe as big as he is, and a little crazy. Of the ten in
`options/miner_overview.png`, 01 `old_prospector` was chosen.

## Animations

| Animation | Chosen | Turned down |
|---|---|---|
| Walk | A, pickaxe on his shoulder | Walking stick, sneak |
| Dig, level | B, sidearm swing | Overhead chop, stuck in the wall |
| Dig, up | B, jab | Uppercut, hit and duck |
| Dig, down | C, hop | Overhead chop, kneel |
| Dig, across a corner | C, leap | Two hands, one hand |
| Dig, from a ladder | E, leap | Back to us, lean out, no hands, drop, heave, chop and pry |
| Place a ladder | B, slam | Hammer, feed it up |
| Step up | A, hooks the pickaxe on the ledge | Scramble, jump |
| Step down | A, hop | Slide, lower himself |
| Climb a ladder | A, hand over hand, pickaxe on his back | One hand, inchworm |
| Fall and landing | A, flails, hat flies off | Holds his hat, beard over his face |
| Carrying gold | A, sack over his shoulder | Bundle on the pickaxe, huge nugget |
| Dropping it off | A, leaves the sack, which empties into the Hall | Toss, stream of coins |
| Needs attention | A's jump with B's speech bubble | Shout, frantic |
| Blocked | B, scratches his head | Shrug, wait |
| Fight, level | B, the sidearm swing | Chop, shove |
| Fight, one block up | B, jab | Chop up, scoop |
| Fight, one block down | A, chop past the edge | Lunge, golf swing |
| Fight on a ladder | A, one hand | Two hands, boot |
| Getting hit | A, hat pops up | Brace, sway |
| Death | A, hat drifts onto his face | Down with his pickaxe, grave marker |
| Knocked down | C, sat down | Flat out, tumble |
| Arriving | B, his hat comes late | Cough, wrong way |
| Cheer | A, tosses his hat | Jig, struck gold |
| Sulk | B, sits with his chin in his hands | Hat off, stamps on his hat |

The first ladder digs were all turned down: he sat too high, the swings had no force, and
his hands left the shaft. Since then every swing moves his whole body, and his hands and
arms stay inside a one-block shaft. Digging straight up a shaft got its own version of the
jab for that reason, with the pickaxe above his hat.

The death was redrawn as one simple fall. The first finished version flailed too much, and
only the hat should keep moving.

## The ground

| Effect | Chosen | Turned down |
|---|---|---|
| Cracks | B, a bite out of the side he hit | Branching, shattered |
| Chips | A, bits that bounce and fall with the ground | Dust, clods |
| Breaking | B, crumbles into a heap | Burst, strip by strip |
| Ore wearing down | C, hollowed out from the side he hit | Picked out, shrinking |

The finished art comes from `tools/art/draw_miner.lua` and `tools/art/draw_dig_effects.lua`.
