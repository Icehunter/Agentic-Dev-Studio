---
name: tool-contract-checklist
description: Use when writing the full-rigor design contract for a CLI, automation script, or pipeline.
---

# Tool contract checklist

Write `docs/design/tool-contract.md` at full rigor. Answer these questions or
explain why they do not apply.

1. Invocation and inputs. What arguments, configuration, or input formats are
   supported? Give one representative invocation and its expected result.
2. Outputs. What goes to stdout, stderr, and files? Which output formats and
   exit codes can callers rely on?
3. Side effects. Which files or systems can change? Describe overwrite behavior,
   dry runs if supported, and behavior when the same job runs twice.
4. Failures. What happens on invalid input, interrupted runs, and partial writes?
   Explain safe retry or recovery where applicable.
