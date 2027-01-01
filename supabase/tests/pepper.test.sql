-- Tries to break hand by hand pepper scoring. Rolls back.
\set QUIET 1
\pset tuples_only on
\pset format unaligned
BEGIN;
\ir helpers.psql

INSERT INTO v SELECT 'house', pg_temp.run('owner', $q$select create_place('Test House')$q$);
SELECT pg_temp.run(k, format('select join_place(%L)', (SELECT code FROM place_codes WHERE place_id = (SELECT val::uuid FROM v WHERE v.k = 'house')))) IS NULL FROM unnest(ARRAY['player', 'stranger']) k \g /dev/null
INSERT INTO place_guests (id, place_id, name) SELECT pg_temp.id('g' || n), (SELECT val::uuid FROM v WHERE k = 'house'), 'G' || n FROM generate_series(1, 20) n;
CREATE FUNCTION pg_temp.cards(style text, tables int, teams int, type text DEFAULT 'b3d1c2a8-94e7-4f6d-8a1b-60c9d4be5a22') RETURNS text LANGUAGE sql AS $$
  SELECT format('select start_cards(gen_random_uuid(), %s, %L, %L, %L, ''doubles'', %s)', pg_temp.v('house'), type, style,
    (SELECT jsonb_agg(jsonb_build_object('guest_id', pg_temp.id('g' || n), 'team', (n + 1) / 2)) FROM generate_series(1, teams * 2) n), tables) $$;
CREATE FUNCTION pg_temp.hand(key text, n int, bidder int, other int, call text, bid int, taken int, tricks int DEFAULT 6, id uuid DEFAULT gen_random_uuid()) RETURNS text LANGUAGE sql AS $$
  SELECT format('select record_hand(%L, %s, %s, %s, %s, %L, %L, %L, %L)::text', id, pg_temp.v(key), n, bidder, other, call, bid, taken, tricks) $$;
CREATE FUNCTION pg_temp.unhand(key text, one int, two int, n int) RETURNS text LANGUAGE sql AS $$ SELECT format('select undo_hand(%s, %s, %s, %s)::text', pg_temp.v(key), one, two, n) $$;
CREATE FUNCTION pg_temp.detail(key text, path text) RETURNS text LANGUAGE sql AS $$ SELECT format('select event_detail(%s) #>> %L', pg_temp.v(key), path) $$;
CREATE FUNCTION pg_temp.line(key text) RETURNS text LANGUAGE sql AS $$ SELECT format('select concat(event_detail(%s) #>> ''{state,table}'', event_detail(%1$s) #>> ''{state,queue}'')', pg_temp.v(key)) $$;
CREATE FUNCTION pg_temp.game(key text, n int) RETURNS text LANGUAGE sql AS $$ SELECT quote_literal(g.id) FROM public.games g JOIN v ON v.k = key AND g.event_id = v.val::uuid WHERE g.position = n AND g.status <> 'voided' $$;
-- The score of the game on now, "a-b"
CREATE FUNCTION pg_temp.now(key text, a int, b int) RETURNS text LANGUAGE sql AS $$ SELECT public.hands_score(val::uuid, a, b) || '-' || public.hands_score(val::uuid, b, a) FROM v WHERE k = key $$;
CREATE FUNCTION pg_temp.is(label text, got text, want text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  IF got IS DISTINCT FROM want THEN RAISE EXCEPTION 'FAILED %: got %, want %', label, got, want; END IF; RETURN 'ok ' || label; END $$;

INSERT INTO v SELECT 't', pg_temp.run('owner', pg_temp.cards('two_teams', 1, 2));
SELECT pg_temp.expect('pepper is to 42', 'owner', pg_temp.detail('t', '{play_to}'), '42');
SELECT pg_temp.expect('by the hand', 'owner', pg_temp.detail('t', '{scoring}'), 'pepper');
SELECT pg_temp.expect('no hands yet', 'owner', pg_temp.detail('t', '{hands}'), '[]');

SELECT pg_temp.expect('bid 4, took 5', 'owner', pg_temp.hand('t', 1, 1, 2, 'bid', 4, 5), '');
SELECT pg_temp.is('scores the tricks', pg_temp.now('t', 1, 2), '5-1');
SELECT pg_temp.expect('bid 4, took 3', 'owner', pg_temp.hand('t', 2, 2, 1, 'bid', 4, 3), '');
SELECT pg_temp.is('loses the bid, others score theirs', pg_temp.now('t', 1, 2), '8--3');
SELECT pg_temp.expect('little pepper', 'owner', pg_temp.hand('t', 3, 1, 2, 'little', NULL, 6), '');
SELECT pg_temp.is('is 7', pg_temp.now('t', 1, 2), '15--3');
SELECT pg_temp.expect('big pepper', 'owner', pg_temp.hand('t', 4, 2, 1, 'big', NULL, 6), '');
SELECT pg_temp.is('is 14', pg_temp.now('t', 1, 2), '15-11');
SELECT pg_temp.expect('big pepper missed', 'owner', pg_temp.hand('t', 5, 1, 2, 'big', NULL, 5), '');
SELECT pg_temp.is('loses 14', pg_temp.now('t', 1, 2), '1-12');
SELECT pg_temp.expect('little pepper missed', 'owner', pg_temp.hand('t', 6, 2, 1, 'little', NULL, 4), '');
SELECT pg_temp.is('loses 7', pg_temp.now('t', 1, 2), '3-5');

SELECT pg_temp.expect('two phones, one hand', 'owner', pg_temp.hand('t', 6, 2, 1, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.expect('not before its turn', 'owner', pg_temp.hand('t', 9, 2, 1, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.expect('no bid', 'owner', pg_temp.hand('t', 7, 1, 2, 'bid', NULL, 4), 'ERROR Pick the bid%');
SELECT pg_temp.expect('bid of nothing', 'owner', pg_temp.hand('t', 7, 1, 2, 'bid', 0, 4), 'ERROR Pick the bid%');
SELECT pg_temp.expect('bid over the tricks', 'owner', pg_temp.hand('t', 7, 1, 2, 'bid', 7, 6), 'ERROR Pick the bid%');
SELECT pg_temp.expect('took too many', 'owner', pg_temp.hand('t', 7, 1, 2, 'bid', 4, 7), 'ERROR Pick the bid%');
SELECT pg_temp.expect('tricks not said', 'owner', pg_temp.hand('t', 7, 1, 2, 'bid', 4, NULL), 'ERROR Pick the bid%');
SELECT pg_temp.expect('made-up call', 'owner', pg_temp.hand('t', 7, 1, 2, 'huge', 4, 4), 'ERROR Pick the bid%');
SELECT pg_temp.expect('someone not playing', 'owner', pg_temp.hand('t', 1, 1, 3, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.expect('against themselves', 'owner', pg_temp.hand('t', 7, 1, 1, 'bid', 4, 4), 'ERROR Pick who%');
SELECT pg_temp.expect('a stranger cannot score', 'stranger', pg_temp.hand('t', 7, 1, 2, 'bid', 4, 4), 'ERROR You cannot%');
SELECT pg_temp.expect('or undo', 'stranger', pg_temp.unhand('t', 1, 2, 6), 'ERROR You cannot%');
SELECT pg_temp.expect('an outsider neither', 'rival', pg_temp.hand('t', 7, 1, 2, 'bid', 4, 4), 'ERROR You cannot%');
SELECT pg_temp.expect('signed out neither', 'anon', pg_temp.hand('t', 7, 1, 2, 'bid', 4, 4), 'ERROR permission denied%');
SELECT pg_temp.expect('hands are not read directly', 'owner', 'select count(*) from card_hands', 'ERROR permission denied%');
SELECT pg_temp.expect('nor written', 'owner', 'delete from card_hands', 'ERROR permission denied%');
SELECT pg_temp.expect('helpers are private: ' || f, 'owner', 'select ' || f || '::text', 'ERROR permission denied%') FROM unnest(ARRAY['hands_score(null, 1, 2)', 'reopen_hands(null)', 'hand_row(null)']) f;

SELECT pg_temp.expect('sent twice', 'owner', q, '') FROM (SELECT pg_temp.hand('t', 7, 1, 2, 'bid', 4, 6, 6, pg_temp.id('hand7')) q) x, generate_series(1, 2);
SELECT pg_temp.is('counts once', pg_temp.now('t', 1, 2), '9-5');
SELECT pg_temp.expect('undo', 'owner', pg_temp.unhand('t', 2, 1, 7), '');
SELECT pg_temp.is('takes it back', pg_temp.now('t', 1, 2), '3-5');
SELECT pg_temp.expect('undo only the last', 'owner', pg_temp.unhand('t', 1, 2, 3), 'ERROR The score has%');

-- 3-5, then big peppers on both sides, to a tie at 42
SELECT pg_temp.expect('eight tricks a hand', 'owner', pg_temp.hand('t', 7, 1, 2, 'big', NULL, 8, 8), '');
SELECT pg_temp.expect('remembered', 'owner', pg_temp.detail('t', '{tricks}'), '8');
SELECT pg_temp.expect('other team too', 'owner', pg_temp.hand('t', 8, 2, 1, 'big', NULL, 8, 8), '');
SELECT pg_temp.expect('big again', 'owner', pg_temp.hand('t', 9, 1, 2, 'big', NULL, 8, 8), '');
SELECT pg_temp.expect('and again', 'owner', pg_temp.hand('t', 10, 2, 1, 'big', NULL, 8, 8), '');
SELECT pg_temp.is('nearly there', pg_temp.now('t', 1, 2), '31-33');
SELECT pg_temp.expect('a long hand', 'owner', pg_temp.hand('t', 11, 1, 2, 'bid', 11, 11, 20), '');
SELECT pg_temp.is('a tie at 42 plays on', pg_temp.now('t', 1, 2), '42-42');
SELECT pg_temp.expect('no game yet', 'owner', format('select jsonb_array_length(event_detail(%s) -> ''games'')', pg_temp.v('t')), '0');
SELECT pg_temp.expect('next hand', 'owner', pg_temp.hand('t', 12, 1, 2, 'bid', 4, 4), '');
SELECT pg_temp.expect('the higher score wins', 'owner', format('select concat(s ->> ''score'', s ->> ''won'') from jsonb_array_elements(event_detail(%s) #> ''{games,0,sides}'') s where s ->> ''entry'' = ''1''', pg_temp.v('t')), '46true');
SELECT pg_temp.expect('the loser keeps theirs', 'owner', pg_temp.detail('t', '{games,0,sides,1,score}'), '44');
SELECT pg_temp.expect('a new game starts', 'owner', pg_temp.detail('t', '{hands}'), '[]');
SELECT pg_temp.expect('its score sheet is kept', 'player', format('select jsonb_array_length(game_hands(%s))', pg_temp.game('t', 1)), '12');
SELECT pg_temp.expect('for members only', 'rival', format('select game_hands(%s)', pg_temp.game('t', 1)), '[]');
SELECT pg_temp.expect('a late hand does not count in it', 'owner', pg_temp.hand('t', 12, 2, 1, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.expect('the last hand sent again', 'owner', format('select record_hand(%L, %s, 12, 1, 2, ''bid'', 4, 4, 6)::text', (SELECT id FROM card_hands WHERE number = 12), pg_temp.v('t')), '');
SELECT pg_temp.expect('does nothing', 'owner', pg_temp.detail('t', '{hands}'), '[]');
SELECT pg_temp.expect('game 2', 'owner', pg_temp.hand('t', 1, 2, 1, 'bid', 4, 4), '');
SELECT pg_temp.expect('game 1 is done', 'owner', format('select undo_table_game(%s, 1)::text', pg_temp.v('t')), 'ERROR The next game%');
SELECT pg_temp.expect('undo the hand', 'owner', pg_temp.unhand('t', 1, 2, 1), '');
SELECT pg_temp.expect('then the game', 'owner', format('select undo_table_game(%s, 1)::text', pg_temp.v('t')), '');
SELECT pg_temp.is('back before its last hand', pg_temp.now('t', 1, 2), '42-42');

-- Typing in the score
CREATE FUNCTION pg_temp.setto(key text, n int, a int, b int, sa int, sb int, id uuid DEFAULT gen_random_uuid()) RETURNS text LANGUAGE sql AS $$
  SELECT format('select set_hands_score(%L, %s, %L, %L, %L, %L, %L)::text', id, pg_temp.v(key), n, a, b, sa, sb) $$;
INSERT INTO v SELECT 's', pg_temp.run('owner', pg_temp.cards('two_teams', 1, 2));
SELECT pg_temp.expect('start from a score', 'owner', q, '') FROM (SELECT pg_temp.setto('s', 1, 2, 1, -5, 30, pg_temp.id('set1')) q) x, generate_series(1, 2);
SELECT pg_temp.is('once', pg_temp.now('s', 1, 2), '30--5');
SELECT pg_temp.expect('play on', 'owner', pg_temp.hand('s', 2, 2, 1, 'bid', 4, 4, 8), '');
SELECT pg_temp.expect('correct it', 'owner', pg_temp.setto('s', 3, 1, 2, 20, 10), '');
SELECT pg_temp.is('corrected', pg_temp.now('s', 1, 2), '20-10');
SELECT pg_temp.expect('tricks are remembered', 'owner', pg_temp.detail('s', '{tricks}'), '8');
SELECT pg_temp.expect('undo it', 'owner', pg_temp.unhand('s', 1, 2, 3), '');
SELECT pg_temp.is('as it was', pg_temp.now('s', 1, 2), '34--1');
SELECT pg_temp.expect('someone scored meanwhile', 'owner', pg_temp.setto('s', 2, 1, 2, 20, 10), 'ERROR The score has%');
SELECT pg_temp.expect('no change', 'owner', pg_temp.setto('s', 3, 1, 2, 34, -1), 'ERROR That is the score%');
SELECT pg_temp.expect('not a win', 'owner', pg_temp.setto('s', 3, 1, 2, 42, 10), 'ERROR That score ends%');
SELECT pg_temp.expect('missing one', 'owner', pg_temp.setto('s', 3, 1, 2, 12, NULL), 'ERROR Type both%');
SELECT pg_temp.expect('silly', 'owner', pg_temp.setto('s', 3, 1, 2, 12, -5000), 'ERROR That score is too%');
SELECT pg_temp.expect('not playing', 'owner', pg_temp.setto('s', 1, 1, 3, 12, 5), 'ERROR The score has%');
SELECT pg_temp.expect('not by a stranger', 'stranger', pg_temp.setto('s', 3, 1, 2, 12, 5), 'ERROR You cannot%');
SELECT pg_temp.expect('nor signed out', 'anon', pg_temp.setto('s', 3, 1, 2, 12, 5), 'ERROR permission denied%');
SELECT pg_temp.expect('a tie at 42 may go on', 'owner', pg_temp.setto('s', 3, 1, 2, 42, 42), '');
SELECT pg_temp.expect('next hand wins', 'owner', pg_temp.hand('s', 4, 1, 2, 'little', NULL, 6), '');
SELECT pg_temp.expect('49 to 42', 'owner', format('select concat(event_detail(%s) #>> ''{games,0,sides,0,score}'', '' '', event_detail(%1$s) #>> ''{games,0,sides,1,score}'')', pg_temp.v('s')), '49 42');
SELECT pg_temp.expect('undo the win', 'owner', format('select undo_table_game(%s, 1)::text', pg_temp.v('s')), '');
SELECT pg_temp.is('back to the tie', pg_temp.now('s', 1, 2), '42-42');
SELECT pg_temp.expect('throw it away', 'owner', format('select end_event(%s, true)::text', pg_temp.v('s')), '');

-- Only the bidder's rival reaching 42 also wins
SELECT pg_temp.expect('missing can hand over the game', 'owner', pg_temp.hand('t', 12, 1, 2, 'bid', 5, 4), '');
SELECT pg_temp.expect('others win', 'owner', pg_temp.detail('t', '{games,0,sides,1,won}'), 'true');
SELECT pg_temp.expect('37 to 44', 'owner', pg_temp.detail('t', '{games,0,sides,0,score}'), '37');

-- A typed final score halfway: undo brings every hand back
SELECT pg_temp.expect('game 2 hand', 'owner', pg_temp.hand('t', 1, 2, 1, 'bid', 4, 4), '');
SELECT pg_temp.expect('called off with a final score', 'owner', format('select record_table_game(%s, 2, 1, 2, 42, 10)::text', pg_temp.v('t')), '');
SELECT pg_temp.expect('fresh game', 'owner', pg_temp.detail('t', '{hands}'), '[]');
SELECT pg_temp.expect('undo it', 'owner', format('select undo_table_game(%s, 2)::text', pg_temp.v('t')), '');
SELECT pg_temp.is('hand is still there', pg_temp.now('t', 1, 2), '2-4');

SELECT pg_temp.expect('the list counts every hand so far', 'owner', format('select string_agg(s ->> ''score'', '' to '') from jsonb_array_elements(place_events(%s)) e, jsonb_array_elements(e -> ''sides'') s', pg_temp.v('house')), '39 to 48');
SELECT pg_temp.expect('end the night', 'owner', format('select end_event(%s, false)::text', pg_temp.v('t')), '');
SELECT pg_temp.expect('over', 'owner', pg_temp.hand('t', 2, 2, 1, 'bid', 4, 4), 'ERROR This event is over%');
SELECT pg_temp.expect('no undo either', 'owner', pg_temp.unhand('t', 1, 2, 1), 'ERROR This event is over%');

INSERT INTO v SELECT 'e', pg_temp.run('owner', pg_temp.cards('two_teams', 1, 2, '5f0b7c1e-3a64-4d0b-9c55-7e1f2f6f7a10'));
SELECT pg_temp.expect('euchre is as before', 'owner', pg_temp.hand('e', 1, 1, 2, 'bid', 4, 4), 'ERROR This game is not%');
SELECT pg_temp.expect('and says so', 'owner', format('select coalesce(event_detail(%s) ->> ''scoring'', ''none'')', pg_temp.v('e')), 'none');

-- King of the table, two tables: each has its own game
CREATE FUNCTION pg_temp.win(key text, w int, l int) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  FOR i IN 1 + (SELECT count(*) FROM public.card_hands h JOIN v ON v.k = key AND h.event_id = v.val::uuid WHERE h.game_id IS NULL AND h.bidder IN (w, l) AND h.other IN (w, l)) .. 20 LOOP
    PERFORM pg_temp.run('owner', pg_temp.hand(key, i, w, l, 'big', NULL, 6));
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.card_hands h JOIN v ON v.k = key AND h.event_id = v.val::uuid WHERE h.game_id IS NULL AND h.bidder IN (w, l) AND h.other IN (w, l));
  END LOOP; END $$;
INSERT INTO v SELECT 'k', pg_temp.run('owner', pg_temp.cards('king_of_table', 2, 6));
SELECT pg_temp.expect('table 1', 'owner', pg_temp.hand('k', 1, 1, 2, 'bid', 4, 4), '');
SELECT pg_temp.expect('table 2 counts on its own', 'owner', pg_temp.hand('k', 1, 3, 4, 'bid', 4, 5), '');
SELECT pg_temp.expect('teams on different tables', 'owner', pg_temp.hand('k', 1, 1, 3, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.expect('a team in line', 'owner', pg_temp.hand('k', 1, 1, 5, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.win('k', 1, 2) \g /dev/null
SELECT pg_temp.expect('king stays, next comes on', 'owner', pg_temp.line('k'), '[1, 5, 3, 4][6, 2]');
SELECT pg_temp.is('table 2 goes on', pg_temp.now('k', 3, 4), '5-1');
SELECT pg_temp.is('fresh game at table 1', pg_temp.now('k', 1, 5), '0-0');
SELECT pg_temp.expect('new hand', 'owner', pg_temp.hand('k', 1, 5, 1, 'bid', 4, 4), '');
SELECT pg_temp.expect('undo waits for it', 'owner', format('select undo_table_game(%s, 1)::text', pg_temp.v('k')), 'ERROR The next game%');
SELECT pg_temp.expect('swap by mistake', 'owner', format('select set_table(%s, 1, 6, 1)::text', pg_temp.v('k')), '');
SELECT pg_temp.expect('swap back', 'owner', format('select set_table(%s, 1, 5, 1)::text', pg_temp.v('k')), '');
SELECT pg_temp.is('nothing lost', pg_temp.now('k', 5, 1), '4-2');
SELECT pg_temp.expect('swap for good', 'owner', format('select set_table(%s, 1, 6, 1)::text', pg_temp.v('k')), '');
SELECT pg_temp.win('k', 1, 6) \g /dev/null
SELECT pg_temp.expect('5 is on again', 'owner', pg_temp.line('k'), '[1, 5, 3, 4][2, 6]');
SELECT pg_temp.is('with a clean score', pg_temp.now('k', 1, 5), '0-0');
SELECT pg_temp.is('and table 2 still goes on', pg_temp.now('k', 3, 4), '5-1');

-- Tournament, double elimination
INSERT INTO v SELECT 'c', pg_temp.run('owner', replace(pg_temp.cards('tournament', 1, 4), '''doubles'', 1)', '''doubles'', 1, ''Cup'', ''single'')'));
SELECT pg_temp.expect('a tournament hand', 'owner', pg_temp.hand('c', 1, 1, 4, 'bid', 4, 4), '');
SELECT pg_temp.expect('teams that do not meet', 'owner', pg_temp.hand('c', 1, 1, 2, 'bid', 4, 4), 'ERROR The score has%');
SELECT pg_temp.expect('set a tournament score', 'owner', pg_temp.setto('c', 2, 4, 1, 0, 4), '');
SELECT pg_temp.expect('not for teams that do not meet', 'owner', pg_temp.setto('c', 1, 1, 2, 5, 4), 'ERROR The score has%');
SELECT pg_temp.win('c', 1, 4) \g /dev/null
SELECT pg_temp.expect('goes through', 'owner', format('select count(*) from games where event_id = %s and status = ''completed''', pg_temp.v('c')), '1');
SELECT pg_temp.win('c', 2, 3) \g /dev/null
SELECT pg_temp.expect('the final', 'owner', pg_temp.hand('c', 1, 2, 1, 'bid', 4, 4), '');
SELECT pg_temp.expect('has started, so no undo', 'owner', format('select undo_rack(%s, 1)::text', pg_temp.game('c', 1)), 'ERROR The next match%');
SELECT pg_temp.expect('take back its hand', 'owner', pg_temp.unhand('c', 1, 2, 1), '');
SELECT pg_temp.expect('now it can', 'owner', format('select undo_rack(%s, 1)::text', pg_temp.game('c', 1)), '');
SELECT pg_temp.is('before its last hand', pg_temp.now('c', 1, 4), '32-0');
SELECT pg_temp.win('c', 1, 4) \g /dev/null
SELECT pg_temp.win('c', 2, 1) \g /dev/null
SELECT pg_temp.expect('and it is over', 'owner', pg_temp.detail('c', '{status}'), 'completed');
SELECT pg_temp.expect('won by 2', 'owner', pg_temp.detail('c', '{winner}'), '2');
ROLLBACK;
\echo ALL PASSED
