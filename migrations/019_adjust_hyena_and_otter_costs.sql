-- Update the shipped prices in existing collections and matches.
UPDATE cards AS c
SET cost = balance.new_cost
FROM (VALUES
    ('Gravel Hyena', 3, 4),
    ('Gutter Otter Pup', 3, 2)
) AS balance(name, old_cost, new_cost)
WHERE c.name = balance.name
  AND c.type_cost = 'BONES'
  AND c.cost = balance.old_cost;
