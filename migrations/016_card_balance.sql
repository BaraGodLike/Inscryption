-- Existing catalogs may have custom values. Upgrade only the previous defaults.
UPDATE cards AS c
SET damage = balance.new_damage,
    hp = balance.new_hp,
    cost = balance.new_cost
FROM (VALUES
    ('Shroud Ant',       'BONES', 0, 2, 1, 0, 2, 2),
    ('Hollow Elk',       'BLOOD', 2, 4, 2, 2, 3, 2),
    ('Dreg Toad',        'BONES', 1, 3, 2, 1, 3, 3),
    ('Gloam Lynx',       'BLOOD', 2, 2, 2, 2, 2, 1),
    ('Riven Scorpion',   'BLOOD', 1, 1, 2, 1, 1, 1),
    ('Mire Viper',       'BLOOD', 0, 2, 2, 0, 2, 1),
    ('Mould Skunk',      'BLOOD', 0, 3, 1, 1, 3, 1),
    ('Oath Rabbit',      'BONES', 0, 1, 2, 0, 2, 1)
) AS balance(name, cost_type, old_damage, old_hp, old_cost, new_damage, new_hp, new_cost)
WHERE c.name = balance.name
  AND c.type_cost = balance.cost_type::card_cost_type
  AND (c.damage, c.hp, c.cost) = (balance.old_damage, balance.old_hp, balance.old_cost);
