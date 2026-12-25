---
name: Feature request
about: Propose a new query, column type, module or improvement
title: "[feature] "
labels: enhancement
---

## The problem

What are you trying to build, and where does Ronin Sim get in the way or fall short?

## The proposal

What would you add or change? Sketch the API if you can (names, parameters, return values).

## Cost and determinism

- Does it run in a per-tick hot path? Roughly how many entities or calls per tick?
- Must it stay bit-identical across runs (state, inputs, replays), or is it presentation only?

## Alternatives

What did you try instead, in your own code or with another addon?
