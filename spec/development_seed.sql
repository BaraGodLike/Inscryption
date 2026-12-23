-- Project catalog. Included by migration 014 after the schema is available.
INSERT INTO abilities (name, description) VALUES
    ('Hive', 'Creates a bee when damaged by an attack.'),
    ('Runner', 'Moves after attacking.'),
    ('Death Touch', 'Kills a creature struck by this card.'),
    ('Fledgling', 'Grows up after a complete round in battle.'),
    ('Bone King', 'Grants four bones on death.'),
    ('Amphibian', 'Allows an attack to pass through.'),
    ('Unkillable', 'Returns to hand after death.'),
    ('Spikes', 'Damages the attacker after receiving damage.'),
    ('Guardian', 'Moves in response to an opposing card.'),
    ('Flying', 'Attacks past ordinary opposing creatures.'),
    ('Worthy Sacrifice', 'Provides three blood when sacrificed.'),
    ('Mighty Leap', 'Blocks flying attacks.'),
    ('Split Strike', 'Attacks diagonally left and right.'),
    ('Leader', 'Increases adjacent allies damage.'),
    ('Stinky', 'Reduces opposing damage.'),
    ('Ant', 'Damage depends on allied ants in battle.')
ON CONFLICT (name) DO NOTHING;

INSERT INTO cards (name, damage, hp, cost, type_cost, is_collectible, rarity) VALUES
    ('Squirrel',         0, 1, 0, 'NOTHING', FALSE, 0),
    ('Bee',              1, 1, 0, 'NOTHING', FALSE, 0),
    ('Lantern Owl',      2, 3, 0, 'NOTHING', FALSE, 1),
    ('Ash Pika',         0, 2, 0, 'NOTHING', TRUE,  0),
    ('Bramble Marten',   1, 2, 1, 'BLOOD',   TRUE,  0),
    ('Soot Kite',        1, 1, 1, 'BLOOD',   TRUE,  0),
    ('Thornback Badger', 1, 3, 1, 'BLOOD',   TRUE,  0),
    ('Gloam Lynx',       2, 2, 1, 'BLOOD',   TRUE,  1),
    ('Hollow Elk',       2, 3, 2, 'BLOOD',   TRUE,  2),
    ('Lantern Owlet',    0, 2, 1, 'BLOOD',   TRUE,  1),
    ('Dreg Toad',        1, 3, 3, 'BONES',   TRUE,  0),
    ('Grave Jackal',     1, 2, 2, 'BONES',   TRUE,  1),
    ('Tallow Wasp',      1, 2, 1, 'BLOOD',   TRUE,  1),
    ('Pale Ferret',      1, 1, 3, 'BONES',   TRUE,  2),
    ('Mire Viper',       0, 2, 1, 'BLOOD',   TRUE,  2),
    ('Riven Scorpion',   1, 1, 1, 'BLOOD',   TRUE,  1),
    ('Moss Ibex',        1, 3, 1, 'BLOOD',   TRUE,  0),
    ('Mould Skunk',      1, 3, 1, 'BLOOD',   TRUE,  0),
    ('Shroud Ant',       0, 2, 2, 'BONES',   TRUE,  0),
    ('Oath Rabbit',      0, 2, 1, 'BONES',   TRUE,  1),
    ('Cinder Wolverine', 3, 2, 6, 'BONES',  TRUE,  1),
    ('Barrow Bear',      4, 1, 2, 'BLOOD',   TRUE,  2),
    ('Flint Boar',       2, 4, 2, 'BLOOD',   TRUE,  1),
    ('Sepulcher Crow',   2, 1, 4, 'BONES',   TRUE,  2),
    ('Cairn Tortoise',   1, 4, 5, 'BONES',   TRUE,  0),
    ('Gutter Otter Pup', 0, 2, 2, 'BONES',   TRUE,  1),
    ('Gutter Otter',     3, 2, 0, 'NOTHING', FALSE, 1),
    ('Hush Heron',       1, 2, 2, 'BONES',   TRUE,  0),
    ('Gravel Hyena',     3, 1, 4, 'BONES',   TRUE,  1),
    ('Widow Moth',       1, 1, 2, 'BONES',   TRUE,  0)
ON CONFLICT (name) DO NOTHING;

-- Backfill artwork for both new and existing catalogs while keeping custom art.
UPDATE cards AS c
SET art_path = '/images/cards/' || art.slug || '.webp'
FROM (VALUES
    ('Ash Pika', 'ash-pika'),
    ('Squirrel', 'squirrel'),
    ('Bee', 'bee'),
    ('Lantern Owl', 'lantern-owl'),
    ('Bramble Marten', 'bramble-marten'),
    ('Soot Kite', 'soot-kite'),
    ('Thornback Badger', 'thornback-badger'),
    ('Gloam Lynx', 'gloam-lynx'),
    ('Hollow Elk', 'hollow-elk'),
    ('Lantern Owlet', 'lantern-owlet'),
    ('Dreg Toad', 'dreg-toad'),
    ('Grave Jackal', 'grave-jackal'),
    ('Tallow Wasp', 'tallow-wasp'),
    ('Pale Ferret', 'pale-ferret'),
    ('Mire Viper', 'mire-viper'),
    ('Riven Scorpion', 'riven-scorpion'),
    ('Moss Ibex', 'moss-ibex'),
    ('Mould Skunk', 'mould-skunk'),
    ('Shroud Ant', 'shroud-ant'),
    ('Oath Rabbit', 'oath-rabbit'),
    ('Cinder Wolverine', 'cinder-wolverine'),
    ('Barrow Bear', 'barrow-bear'),
    ('Flint Boar', 'flint-boar'),
    ('Sepulcher Crow', 'sepulcher-crow'),
    ('Cairn Tortoise', 'cairn-tortoise'),
    ('Gutter Otter Pup', 'gutter-otter-pup'),
    ('Gutter Otter', 'gutter-otter'),
    ('Hush Heron', 'hush-heron'),
    ('Gravel Hyena', 'gravel-hyena'),
    ('Widow Moth', 'widow-moth')
) AS art(card_name, slug)
WHERE c.name = art.card_name AND NULLIF(btrim(c.art_path), '') IS NULL;

INSERT INTO card_abilities (card_id, ability_id)
SELECT c.id, a.id
FROM (VALUES
    ('Bramble Marten', 'Guardian'), ('Soot Kite', 'Flying'),
    ('Thornback Badger', 'Spikes'), ('Gloam Lynx', 'Runner'),
    ('Hollow Elk', 'Leader'), ('Lantern Owlet', 'Fledgling'),
    ('Lantern Owl', 'Flying'), ('Dreg Toad', 'Amphibian'),
    ('Grave Jackal', 'Bone King'), ('Tallow Wasp', 'Hive'),
    ('Pale Ferret', 'Unkillable'), ('Mire Viper', 'Death Touch'),
    ('Riven Scorpion', 'Split Strike'), ('Moss Ibex', 'Mighty Leap'),
    ('Mould Skunk', 'Stinky'), ('Shroud Ant', 'Ant'), ('Oath Rabbit', 'Worthy Sacrifice'),
    ('Sepulcher Crow', 'Flying'), ('Gutter Otter Pup', 'Fledgling'),
    ('Hush Heron', 'Guardian'), ('Widow Moth', 'Flying')
) AS assignments(card_name, ability_name)
JOIN cards c ON c.name = assignments.card_name
JOIN abilities a ON a.name = assignments.ability_name
ON CONFLICT DO NOTHING;

-- The combat engine uses parent_id as the starting card and cub_id as its evolution.
INSERT INTO cubs (parent_id, cub_id)
SELECT fledgling.id, adult.id
FROM (VALUES ('Lantern Owlet', 'Lantern Owl'), ('Gutter Otter Pup', 'Gutter Otter')) AS growth(young_name, adult_name)
JOIN cards fledgling ON fledgling.name = growth.young_name
JOIN cards adult ON adult.name = growth.adult_name
ON CONFLICT DO NOTHING;

-- Keep existing collections and offers valid, but stop offering the old test cards.
UPDATE cards SET in_reward_pool = FALSE
WHERE in_reward_pool AND name IN ('Training Dummy', 'Stoat', 'Wolf', 'Mantis', 'Skeleton', 'Gravedigger', 'Adder');

-- Replace the known test decks and fill empty decks. Preserve custom starter decks.
WITH deck AS (
    SELECT array_agg(c.name::text ORDER BY s.position) AS names
    FROM starter_deck s JOIN cards c ON c.id = s.card_id
)
INSERT INTO starter_deck (position, card_id)
SELECT slots.position, c.id
FROM (VALUES
    (1, 'Ash Pika'), (2, 'Ash Pika'), (3, 'Bramble Marten'),
    (4, 'Soot Kite'), (5, 'Thornback Badger'), (6, 'Gloam Lynx')
) AS slots(position, card_name)
JOIN cards c ON c.name = slots.card_name
CROSS JOIN deck
WHERE deck.names IS NULL
    OR deck.names = array_fill('Training Dummy'::text, ARRAY[6])
    OR deck.names = ARRAY['Training Dummy', 'Training Dummy', 'Stoat', 'Stoat', 'Wolf', 'Mantis']
ON CONFLICT (position) DO UPDATE SET card_id = EXCLUDED.card_id;

-- Upgrade the exact zero-rating demo sequence. Keep its IDs and claim history.
DO $$
DECLARE
    v_legacy_ids INTEGER[];
BEGIN
    IF ARRAY(SELECT rating FROM awards ORDER BY id) = ARRAY[0, 0]
       AND ARRAY(SELECT type FROM awards ORDER BY id) = ARRAY['ADD'::award_type, 'DELETE'::award_type]
       AND NOT EXISTS (SELECT 1 FROM players_awards_cards) THEN
        v_legacy_ids := ARRAY(SELECT id FROM awards ORDER BY id);
        UPDATE awards SET rating = 25 WHERE id = v_legacy_ids[1];
        UPDATE awards SET rating = 75 WHERE id = v_legacy_ids[2];
        INSERT INTO awards (rating, type) VALUES (125, 'ADD');
    END IF;
END;
$$;

-- Install the original milestones before migration 017 extends the default sequence.
INSERT INTO awards (rating, type)
SELECT rating, kind::award_type
FROM (VALUES (25, 'ADD'), (75, 'DELETE'), (125, 'ADD')) AS initial(rating, kind)
WHERE NOT EXISTS (SELECT 1 FROM awards)
ORDER BY rating;
