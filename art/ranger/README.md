# Ranger Concepts

How the Ranger's look was chosen (#73). Everything here is a concept; the finished art is
`village-assault/assets/troops/ranger_lvl1.aseprite`.

## Style

There was no vision for her look, so the ten in `options/ranger_overview.png` range widely.
04 `huntress` was chosen as a good mix of whimsy and seriousness, with two changes:

- One and a half blocks tall instead of two, so that the Brute stays imposing. She still
  counts as two blocks.
- She holds her bow low and ready with both hands, like 01 `dark_hood`.

Of three builds, the one with a big head and short legs was chosen over longer legs and a
bow taller than she is: `options/ranger_11_huntress_short.aseprite`.

## Animations

| Animation | Chosen | Turned down |
|---|---|---|
| Walk | A, quick steps that bounce a single pixel | Level head, long stride, march, skip |
| Shoot, level | C, nocks overhead and draws as the bow comes down | Under the chin, eye along the arrow |
| Shoot, up and down | B, one knee to shoot up, out over the edge to shoot down | Whole body, arms only |
| Shoot from a ladder | A, leans out over the drop | Back to the rungs, string in her teeth |
| Getting hit | C, stagger | Grit, duck |
| Death | B, onto one knee and flat on her face | Flat on her back, last arrow |
| Step up, one and two blocks | A, vault | Clamber, leap |
| Step down, one and two blocks | A, hop | Sit and drop, flip |
| Fall and landing | C, flails and lands on her rear | Arms up, cat |
| Ladder climb | A, hand over hand | Bow in hand, two at a time |
| Knocked down | A, on her seat | Flat and springs up, backward roll |
| Arriving | B, tosses her braid | Already aiming, kneeling |
| Cheer | C, trick shot | Bow in the air, spin |
| Sulk | A, kicks the dirt | Sits, hides in her collar |
| Confused | B, scratches her head with an arrow | Looks around, shrugs |

What was asked for along the way:

- Arms and bow in front of her fur collar, not behind it.
- A walk that moves her whole body, but barely bounces. In the first try her head moved
  4 px, which was far too much.
- Falling on her face instead of her back, so that dropping to one knee leads into it.
- Closed eyes instead of X's while she sees stars.

The finished art comes from `tools/art/draw_ranger.lua`.
