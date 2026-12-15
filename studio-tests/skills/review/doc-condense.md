# Skill test spec for /doc-condense

## Approved document with review history

A dedicated branch has an approved design document containing a Summary,
an active requirement and acceptance criterion, a dated review note, and a
superseded rule that remained superseded through a later completed review.
The registry and another design document contain no live use of the old rule.

- [ ] The skill reads the document by section and proposes named destinations.
- [ ] The skill waits for approval before writing.
- [ ] On approval, both passages reach their destinations verbatim and the
  active criteria, rules, Summary and status stay unchanged.
- [ ] The summary lists before and after counts, acceptance IDs, search
  evidence, and updated references.

## Stop conditions

Repeat with each of the following conditions separately.

- [ ] A draft document stops before writes.
- [ ] A rule superseded in the approving review remains in the source.
- [ ] A distant reference that still uses the old rule leaves it in the source.
- [ ] A request that changes an active acceptance criterion goes to review.
