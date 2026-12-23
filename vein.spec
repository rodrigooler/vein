# Syntax: AGENTS.md. Regenerate and test with ./check.sh.
resource product products
  name         str    required max=200
  price_cents  money  required
