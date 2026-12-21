---
name: redact
description: "Remove or mask personal and sensitive information from text before it's shared: names, emails, phone numbers, addresses, IDs, account numbers. Use for \"anonymize this\", \"remove personal info\", or before posting logs or documents."
---

# Redact

Make text safe to share while keeping it useful.

## Steps

1. Find personal and sensitive data: names, email addresses, phone numbers, postal addresses, dates of birth, government IDs, bank and card numbers, IP addresses, access tokens and keys, health details, and anything else that identifies someone.
2. Replace each item with a consistent placeholder, so the text still makes sense: the same person is always [PERSON 1], the same email always [EMAIL 1].
3. Return the redacted text in full, then a short table of what was replaced (category and count). Don't repeat the original values.
4. Point out anything you weren't sure about, such as an uncommon name or an internal project codename.

## Rules

- When in doubt, redact.
- Keep the structure and non-sensitive content exactly as it was.
- Remind the user that context, like a job title plus a city, can still identify someone.
