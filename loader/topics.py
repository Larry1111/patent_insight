"""Sort patents into topics by their CPC codes, as defined in fields.toml."""


def matcher(rules):
    """Return a function that says whether a code such as H01M10/613 falls under any rule."""
    tests = []
    for rule in rules:
        first, _, last = rule.partition("-")
        group, _, low = first.partition("/")
        high = last.partition("/")[2] or low
        tests.append((group, low, high))

    def matches(code):
        group, _, sub = code.partition("/")
        # Subgroups sort like decimals: 10/613 sits between 10/61 and 10/62.
        return any(group == g and (not low or (sub >= low and sub[:len(high)] <= high)) for g, low, high in tests)
    return matches
