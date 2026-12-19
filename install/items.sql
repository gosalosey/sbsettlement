-- Items the settlement builder uses. Ones your server already has are left as they are.
INSERT IGNORE INTO `items` (`item`, `label`, `limit`, `can_remove`, `type`, `usable`, `desc`) VALUES
('settlement_plans', 'Settler''s Building Plans', 5, 1, 'item_standard', 1, 'Use it to plant a claim flag and raise a homestead, piece by piece.'),
('wood', 'Soft Wood', 500, 1, 'item_standard', 0, 'A type of wood that is soft and easy to work with.'),
('hwood', 'Hard Wood', 500, 1, 'item_standard', 0, 'Durable and strong wood used in various applications.'),
('rock', 'Rock', 500, 1, 'item_standard', 0, 'A solid piece of stone.'),
('iron', 'Iron', 500, 1, 'item_standard', 0, 'A strong and durable metal.'),
('nails', 'Nails', 500, 1, 'item_standard', 0, 'Small metal fasteners used for joining materials.'),
('cloth', 'Cloth', 500, 1, 'item_standard', 0, 'Simple cloth with many uses.'),
('fibers', 'Fibers', 500, 1, 'item_standard', 0, 'Plant fibers for crafting or weaving.'),
('lockpick', 'Lockpick', 20, 1, 'item_standard', 1, 'A handy tool used for picking locks.'),
('dynamite', 'Dynamite', 20, 1, 'item_standard', 1, 'Handle with care.');
