# Link Root Plan

| Field  | Value  |
| ------ | ------ |
| Status | Active |
| Owner  | @test  |

## Problem

Module links must stay inside the plan root (ISS-002).

## Success Criteria

- [ ] Out-of-root links are reported without probing the filesystem

## Modules

| Module                                         | Purpose                     | Status |
| ---------------------------------------------- | --------------------------- | ------ |
| [inside](./modules/inside.aps.md)              | Resolves inside the root    | Ready  |
| [roundtrip](./modules/../modules/inside.aps.md) | Climbs and returns          | Ready  |
| [escape](../outside.aps.md)                    | Climbs above the root       | Ready  |
| [deep](./modules/../../plans/modules/inside.aps.md) | Exists, but leaves the root | Ready  |
| [absolute](/etc/hostname)                      | Absolute path               | Ready  |
| [backslash](..\outside.aps.md)                 | Windows-style climb         | Ready  |
| [missing](./modules/missing.aps.md)            | Inside the root, missing    | Ready  |

### Conductor / Crosscutting

| Module                                  | Purpose                          | Status |
| --------------------------------------- | -------------------------------- | ------ |
| [conductor-escape](../outside.aps.md)   | W006 must not open this target   | Ready  |
