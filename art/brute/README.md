# Brute Concepts

How the Brute's look was chosen (#63). Everything here is a concept; the finished art
is `village-assault/assets/troops/brute_lvl1.aseprite`.

## Style

- **Round 1:** 01 to 10, in `options/brute_overview.png`. All turned down as too comic.
- **Round 2:** 11 to 15 (called A to E), in `options/brute_overview_2.png`. A serious,
  mysterious, underfunded knight whose face is hidden.
- **Chosen:** B.2, `options/brute_12b_iron_beard_two_hands.aseprite`.

## Animations

| Animation | Chosen | Turned down |
|---|---|---|
| Walk | A, trudge | Mace on the shoulder, drag |
| Heavy blow, level | B, wide sweep | Overhead slam, rising swing |
| Heavy blow, one block up | C, ram | Slam onto the ledge, rising swing |
| Heavy blow, one block down | B, kneeling sweep | Chop past the edge, pile driver |
| Getting hit | A, shrug | Head snap, brace |
| Death | C, dies kneeling against his mace | Face down, felled tree |
| Step up, one and two blocks | C, jump | Haul, mace as a post |
| Step down, one and two blocks | A, heavy drop | Mace first, just walks off |
| Fall and landing | A, braced | Like a statue, slam |
| Ladder climb | C, squeezed in | One boot on the wall, one-handed |
| Arriving | C, rises from one knee | Already there, heavy landing |
| Cheer | B, pounds the mace like a drum | Raises the mace, one nod |
| Sulk | A, lowers the mace | Drops the mace, waits for orders |
| Ladder fight | B, ram and stomp, redrawn in the climb's squeezed-in pose | Club, hook and drop |

In the game a blow on a ladder only hurts, so nobody is knocked past him. The windup lasts 0.9 seconds, and he strikes every 3 seconds. After an audit of every
frame, the picks were redrawn so that no arm or mace crosses his face, and the finished
ones come from `tools/art/draw_brute.lua`. `previews/` has the options that weren't picked.
